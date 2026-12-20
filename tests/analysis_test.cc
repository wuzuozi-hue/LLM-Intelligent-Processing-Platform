#include "../chat2Data/common/workPool.h"
#include "../chat2Data/common/analysisSql.h"
#include <cassert>
#include <atomic>
#include <future>
#include <iostream>
int main() {
    using namespace chat2Data;
    const std::string q="SELECT " "@city@, SUM(@amount@) AS @sum@ FROM @orders@ WHERE @amount@ > 80 GROUP BY @city@ ORDER BY 2 DESC LIMIT 10";
    auto parse=[](std::string sql) {
        std::replace(sql.begin(),sql.end(),'@',char(96));
        return AnalysisSql(sql).parse({"orders"});
    };
    auto plan=parse(q);
    assert(plan.limit==10 && plan.op=="SUM" && plan.filter=="amount");
    assert(parse("SELECT '全部' AS @范围@, COUNT(*) AS @数量@ FROM @orders@").field.empty());
    for(auto bad:{q+";",q+"0"+"0",q+" UNION SELECT 1",std::string("UPDATE orders"),std::string("SELECT '全部' AS @范围@, COUNT(*) AS @数量@ FROM @other@")}) {
        try { parse(bad);assert(false); } catch(const std::exception&) {}
    }
    using namespace std::chrono_literals;
    std::promise<void> started,release;
    std::atomic<int> expired{0},finished{0};
    {
        WorkPool workers(1,1,1);
        assert(workers.submit("u1",1s,[&](bool){started.set_value(); release.get_future().wait(); ++finished;}));
        started.get_future().wait();
        assert(!workers.submit("u1",1s,[](bool){}));
        assert(workers.submit("u2",0ms,[&](bool late){if(late) ++expired;}));
        assert(!workers.submit("u3",1s,[](bool){}));
        release.set_value();
    }
    assert(expired==1 && finished==1);
    std::cout<<"aggregate grammar, isolation, admission, expiry, drain OK\n";
}
