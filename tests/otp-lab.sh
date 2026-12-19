#!/bin/bash
# Run from an isolated copy containing compose.local.yml, data/sql, bin/www and tests.
set -euo pipefail
test ! -f .env
mkdir -p out
chmod 700 out
project="otpcheck$(id -u)"
cat > lab.yml <<'YAML'
services:
  sink:
    image: chat2data-local:builder
    entrypoint: [python3, /probe.py]
    volumes:
      - ./tests/otp_sink.py:/probe.py:ro
      - ./out:/out
    networks:
      default:
        aliases: [sms.yunpian.com]
  notify:
    volumes:
      - ./out/sink.pem:/etc/ssl/certs/ca-certificates.crt:ro
    environment:
      CHAT2DATA_SMS_APIKEY: fake-key
      CHAT2DATA_SMS_TEMPLATE: '【测试】验证码{code}，5分钟有效。'
      CHAT2DATA_MAIL_FROM: test@example.invalid
      CHAT2DATA_MAIL_URL: smtp://sink:15252
  user:
    environment:
      CHAT2DATA_SMS_ENABLED: configured
      CHAT2DATA_MAIL_URL: smtp://sink:15252
  gateway:
    networks: [default,frontend]
networks:
  default:
    internal: true
  frontend: {}
YAML
sed '/dev-storage: {condition: service_started}/d' compose.local.yml > base.yml
dc=(sudo -n env CHAT2DATA_PORT=18000 CHAT2DATA_IMAGE=chat2data-local:source docker compose -p "$project" -f base.yml -f lab.yml)
case "$1" in
 up)
    openssl req -x509 -nodes -newkey rsa:2048 -keyout out/sink.key -out out/sink.pem -days 1 -subj /CN=sms.yunpian.com -addext subjectAltName=DNS:sms.yunpian.com 2>/dev/null
    chmod 644 out/sink.pem
    "${dc[@]}" up -d --no-build dev-mysql dev-etcd dev-redis sink
    ;;
 start)
    "${dc[@]}" up -d --no-build user notify
    sleep 5
    "${dc[@]}" up -d --no-build gateway
    ;;
 reset)
    "${dc[@]}" exec -T dev-redis sh -c 'REDISCLI_AUTH="$REDIS_PASSWORD" redis-cli del otp:wait:13800000000' >/dev/null
    ;;
 down) "${dc[@]}" down -v ;;
 *) exit 2 ;;
esac
