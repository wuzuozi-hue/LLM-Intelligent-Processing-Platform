#pragma once
#include <string>
#include <vector>
#include <algorithm>
#include <stdexcept>
#include <cctype>
namespace chat2Data {
// A closed grammar for bridge.query, not a general-purpose SQL parser.
struct Aggregate {
    std::string group, field, op, table, filter, comparison, literal, order;
    unsigned limit=0;
};
class AnalysisSql {
    const std::string& sql;
    size_t pos=0;
    static void check(bool ok) { if (!ok) throw std::invalid_argument("unsupported analysis query"); }
    bool take(const std::string& word) {
        if (sql.compare(pos,word.size(),word)!=0) return false;
        pos+=word.size(); return true;
    }
    void expect(const std::string& word) { check(take(word)); }
    std::string quoted(char quote=96) {
        check(sql.at(pos++)==quote);
        auto start=pos;
        while (pos<sql.size() && sql[pos]!=quote) {
            unsigned char c=sql[pos++];
            check(c>=128 || std::isalnum(c) || c=='_' || c=='-' ||
                  (quote==96 && std::string(" .()%").find(c)!=std::string::npos));
        }
        auto value=sql.substr(start,pos-start);
        check(!value.empty() && value.size()<=512 && pos<sql.size()); ++pos;
        return value;
    }
    std::string digits(size_t n) {
        auto start=pos;
        while(pos<sql.size() && sql[pos]>='0' && sql[pos]<='9') ++pos;
        check(pos>start && pos-start<=n); return sql.substr(start,pos-start);
    }
public:
    explicit AnalysisSql(const std::string& text):sql(text){}
    Aggregate parse(const std::vector<std::string>& allowed,bool syntaxOnly=false) {
        check(sql.size()<=4096);
        Aggregate a;
        expect("SELECT ");
        if (take("'全部' AS ")) quoted();
        else a.group=quoted();
        expect(", ");
        for (auto op:{"SUM","AVG","MAX","MIN","COUNT"}) if (take(op)) {a.op=op;break;}
        check(!a.op.empty()); expect("(");
        if (a.op=="COUNT") expect("*"); else a.field=quoted();
        expect(") AS "); quoted(); expect(" FROM "); a.table=quoted();
        check(syntaxOnly || std::find(allowed.begin(),allowed.end(),a.table)!=allowed.end());
        if (take(" WHERE ")) {
            a.filter=quoted(); expect(" ");
            for(auto op:{">=","<=",">","<","="}) if(take(op)){a.comparison=op;break;}
            check(!a.comparison.empty()); expect(" ");
            auto start=pos;
            if (sql.at(pos)==39) { check(a.comparison=="="); quoted(39); }
            else { take("-"); digits(18); if(take(".")) digits(10); }
            a.literal=sql.substr(start,pos-start);
        }
        if(!a.group.empty()) {
            expect(" GROUP BY "); check(quoted()==a.group); expect(" ORDER BY ");
            for(auto order:{"2 ASC","2 DESC","1 ASC"}) if(take(order)){a.order=order;break;}
            check(!a.order.empty()); expect(" LIMIT ");
            a.limit=std::stoul(digits(3)); check(a.limit>=1 && a.limit<=100);
        }
        check(pos==sql.size()); return a;
    }
};
}
