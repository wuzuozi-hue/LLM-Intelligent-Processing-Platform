#!/bin/bash
set -eu
objects=build/svc_notifyService/CMakeFiles/NotifyService.dir
g++ -std=c++17 -Isvc_notifyService tests/mail_probe.cc "$objects"/{notifyBusiness,emailWorker,emailSender,normalEmailSender,verifyCodeEmailSender}.cc.o -o /tmp/mail_probe -lbite_scaffold -lspdlog -lfmt -lcurl -lpthread
python3 tests/mail_probe.py
