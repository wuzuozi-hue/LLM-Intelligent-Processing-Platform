#pragma once
#include <list>
#include <future>
#include <mutex>
#include <unordered_map>
#include <chrono>
#include <bite_scaffold/rpc.h>
#include <sw/redis++/redis.h>
#include <openssl/sha.h>
namespace aiService {
// Only cache summaries over a fresh query result. Never cache an authorization decision.
class SummaryCache {
    using Clock=std::chrono::steady_clock;
    struct Item { std::string key,value; Clock::time_point until; };
    std::list<Item> recent;
    std::unordered_map<std::string,std::list<Item>::iterator> lru;
    std::unordered_map<std::string,std::shared_future<std::string>> pending;
    std::mutex mu;
public:
    static std::string key(std::initializer_list<std::string> parts) {
        std::string input;
        for (const auto& part:parts) input+=std::to_string(part.size())+":"+part;
        unsigned char bytes[SHA256_DIGEST_LENGTH];
        SHA256(reinterpret_cast<const unsigned char*>(input.data()),input.size(),bytes);
        const char* hex="0123456789abcdef";
        std::string s="report:v2:";
        for (auto b:bytes) {s+=hex[b>>4]; s+=hex[b&15];}
        return s;
    }
    template<class Make>
    std::string get(const std::string& k,sw::redis::Redis& redis,Make make) {
        std::unique_lock<std::mutex> lock(mu);
        auto hit=lru.find(k);
        if(hit!=lru.end()) {
            if(hit->second->until>Clock::now()) {
                recent.splice(recent.begin(),recent,hit->second);
                return recent.front().value;
            }
            recent.erase(hit->second); lru.erase(hit);
        }
        auto other=pending.find(k);
        if(other!=pending.end()) {
            auto wait=other->second;
            lock.unlock();
            return wait.get();
        }
        std::promise<std::string> promise;
        pending.emplace(k,promise.get_future().share());
        lock.unlock();
        try {
            std::string value;
            try { value=redis.get(k).value_or(""); } catch (...) {}
            if(value.empty()) {
                value=make();
                if(value.empty() || value.size()>65536) throw std::runtime_error("invalid report");
                try {redis.setex(k,300+int(k.back()%60),value);} catch (...) {}
            }
            {
                std::lock_guard<std::mutex> hold(mu);
                recent.push_front({k,value,Clock::now()+std::chrono::seconds(45)});
                lru[k]=recent.begin();
                if(recent.size()>128){ lru.erase(recent.back().key);recent.pop_back(); }
                pending.erase(k);
            }
            promise.set_value(value);
            return value;
        } catch(...) {
            std::lock_guard<std::mutex> hold(mu);
            pending.erase(k);
            promise.set_exception(std::current_exception());
            throw;
        }
    }
};
}
