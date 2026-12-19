#include "verifyCodeData.h"
#include <bite_scaffold/log.h>
#include <bite_scaffold/util.h>
#include <bite_scaffold/redis.h>

namespace userService {

VerifyCodeData::VerifyCodeData(std::shared_ptr<sw::redis::Redis> redis)
    : _redis(redis) {
}

bool VerifyCodeData::saveVerifyCodeToCache(const VerifyCodeInfo& verifyCodeInfo) {
    try {
        std::string key = "verifyCode:" + verifyCodeInfo._codeId;
        Json::Value codeJson;
        codeJson["codeId"] = verifyCodeInfo._codeId;
        codeJson["verifyCode"] = verifyCodeInfo._verifyCode;
        codeJson["email"] = verifyCodeInfo._email;
        codeJson["createTime"] = verifyCodeInfo._createTime;

        auto jsonStr = biteutil::JSON::serialize(codeJson);
        if (!jsonStr.has_value()) {
            WRN("Failed to serialize verify code info for cache");
            return false;
        }
        {
            std::lock_guard<std::mutex> lock(_redisMutex);
            _redis->setex(key, VERIFY_CODE_CACHE_TTL_SECONDS, jsonStr.value());
        }

        INF("Verify code saved to cache: codeId={}, email={}", verifyCodeInfo._codeId, verifyCodeInfo._email);
        return true;
    } catch (const std::exception& e) {
        ERR("Failed to save verify code to cache: codeId={}, error={}", verifyCodeInfo._codeId, e.what());
        return false;
    }
}

std::optional<VerifyCodeInfo> VerifyCodeData::getVerifyCodeFromCache(const std::string& codeId) {
    try {
        std::string key = "verifyCode:" + codeId;
        std::string jsonStr;
        {
            std::lock_guard<std::mutex> lock(_redisMutex);
            auto result = _redis->get(key);
            if (!result.has_value() || result.value().empty()) {
                INF("Verify code not found in cache: codeId={}", codeId);
                return std::nullopt;
            }
            jsonStr = result.value();
        }
        auto jsonOpt = biteutil::JSON::unserialize(jsonStr);
        if (!jsonOpt.has_value()) {
            WRN("Failed to unserialize verify code from cache: codeId={}", codeId);
            return std::nullopt;
        }
        Json::Value codeJson = jsonOpt.value();
        VerifyCodeInfo verifyCodeInfo;
        verifyCodeInfo._codeId = jsonOpt.value()["codeId"].asString();
        verifyCodeInfo._verifyCode = jsonOpt.value()["verifyCode"].asString();
        verifyCodeInfo._email = jsonOpt.value()["email"].asString();
        verifyCodeInfo._createTime = jsonOpt.value()["createTime"].asString();

        INF("Verify code found in cache: codeId={}", codeId);
        return verifyCodeInfo;
    } catch (const std::exception& e) {
        ERR("Failed to get verify code from cache: codeId={}, error={}", codeId, e.what());
        return std::nullopt;
    }
}

bool VerifyCodeData::deleteVerifyCodeFromCache(const std::string& codeId) {
    try {
        std::string key = "verifyCode:" + codeId;
        std::lock_guard<std::mutex> lock(_redisMutex);
        auto res = _redis->del(key);
        if (res == 0) {
            INF("Verify code not found in cache: codeId={}", codeId);
            return false;
        }

        INF("Verify code deleted from cache: codeId={}", codeId);
        return true;
    } catch (const std::exception& e) {
        ERR("Failed to delete verify code from cache: codeId={}, error={}", codeId, e.what());
        return false;
    }
}

// Keep both indexes together in the persistent Redis AOF. Never overwrite an existing binding.
bool VerifyCodeData::bindPhone(const std::string& phone,const std::string& user) {
    std::lock_guard<std::mutex> lock(_redisMutex);
    return _redis->eval<long long>(R"(
        if redis.call('exists',KEYS[1],KEYS[2]) > 0 then return 0 end
        redis.call('mset',KEYS[1],ARGV[1],KEYS[2],ARGV[2])
        return 1
    )", {"auth:phone:"+phone,"auth:user:"+user}, {user,phone}) == 1;
}

std::string VerifyCodeData::phoneOwner(const std::string& phone) {
    std::lock_guard<std::mutex> lock(_redisMutex);
    return _redis->get("auth:phone:"+phone).value_or("");
}

bool VerifyCodeData::allowSend(const std::string& target) {
    std::lock_guard<std::mutex> lock(_redisMutex);
    return _redis->eval<long long>(R"(
        if redis.call('exists',KEYS[1]) == 1 then return 0 end
        for i=2,3 do
            local n=redis.call('incr',KEYS[i])
            if n==1 then redis.call('expire',KEYS[i],3600) end
            if n>tonumber(ARGV[i-1]) then return 0 end
        end
        redis.call('setex',KEYS[1],60,'1')
        return 1
    )", {"otp:wait:"+target,"otp:hour:"+target,std::string("otp:hour:global")}, {"6","100"}) == 1;
}

bool VerifyCodeData::consume(const std::string& id,const std::string& target,const std::string& code) {
    std::lock_guard<std::mutex> lock(_redisMutex);
    return _redis->eval<long long>(R"(
        local raw=redis.call('get',KEYS[1])
        if not raw then return 0 end
        local data=cjson.decode(raw)
        if data.email==ARGV[1] and data.verifyCode==ARGV[2] then
            redis.call('del',KEYS[1],KEYS[2])
            return 1
        end
        local n=redis.call('incr',KEYS[2])
        if n==1 then redis.call('expire',KEYS[2],300) end
        if n>=5 then redis.call('del',KEYS[1]) end
        return 0
    )", {"verifyCode:"+id,"otp:errors:"+id}, {target,code}) == 1;
}

} // namespace userService
