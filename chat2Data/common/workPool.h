#pragma once
#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <deque>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>
#include <stdexcept>

namespace chat2Data {
// Limit queued, running and per-user work independently. Drain on destruction.
class WorkPool {
    using Clock = std::chrono::steady_clock;
    struct Job {
        std::string owner;
        Clock::time_point deadline;
        std::function<void(bool)> run;
    };
    std::mutex mu;
    std::condition_variable cv;
    std::deque<Job> jobs;
    std::unordered_map<std::string,size_t> counts;
    std::vector<std::thread> workers;
    size_t capacity, perUser;
    bool stopped = false;
    void consume() {
        for (;;) {
            std::unique_lock<std::mutex> lock(mu);
            cv.wait(lock,[&]{ return stopped || !jobs.empty(); });
            if (jobs.empty()) return;
            auto job = std::move(jobs.front());
            jobs.pop_front();
            lock.unlock();
            try { job.run(Clock::now() >= job.deadline); }
            catch (...) { /* a failed callback must not kill the worker */ }
            lock.lock();
            if (!--counts.at(job.owner)) counts.erase(job.owner);
        }
    }
    void stop() {
        { std::lock_guard<std::mutex> lock(mu); stopped=true; }
        cv.notify_all();
        for (auto& t: workers) if (t.joinable()) t.join();
    }
public:
    WorkPool(size_t n,size_t cap,size_t user):capacity(cap),perUser(user) {
        if (!n || !cap || !user) throw std::invalid_argument("empty pool");
        try { while (workers.size()<n) workers.emplace_back([this]{consume();}); }
        catch (...) { stop(); throw; }
    }
    ~WorkPool() { stop(); }
    bool submit(std::string owner,std::chrono::milliseconds wait,std::function<void(bool)> run) {
        std::lock_guard<std::mutex> lock(mu);
        if (stopped || jobs.size()>=capacity || counts[owner]>=perUser) return false;
        jobs.push_back({owner,Clock::now()+wait,std::move(run)});
        ++counts[owner];
        cv.notify_one();
        return true;
    }
};
}
