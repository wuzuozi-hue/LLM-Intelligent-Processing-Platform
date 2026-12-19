#pragma once
#include <curl/curl.h>
#include <bite_scaffold/util.h>
#include <cstdlib>
#include <memory>
#include <string>

namespace notifyService {
inline size_t appendSmsResponse(char* ptr,size_t size,size_t count,void* ctx) {
    auto& result=*static_cast<std::string*>(ctx);
    if(result.size()+size*count>16384) return 0;
    result.append(ptr,size*count);
    return size*count;
}

inline bool sendSms(const std::string& phone,const std::string& code) {
    using EC=chat2Data::ErrorCode;
    auto key=std::getenv("CHAT2DATA_SMS_APIKEY");
    auto pattern=std::getenv("CHAT2DATA_SMS_TEMPLATE");
    if(!key || !*key || !pattern || !*pattern)
        throw chat2Data::Chat2DataException(EC::SMS_UNAVAILABLE);
    std::string text(pattern);
    const auto pos=text.find("{code}");
    if(pos==std::string::npos || text.find("{code}",pos+6)!=std::string::npos)
        throw chat2Data::Chat2DataException(EC::SMS_UNAVAILABLE);
    if(phone.size()!=11 || code.size()!=6 ||
       (phone+code).find_first_not_of("0123456789")!=std::string::npos) return false;
    text.replace(pos,6,code);
    std::unique_ptr<CURL,decltype(&curl_easy_cleanup)> client(curl_easy_init(),curl_easy_cleanup);
    auto curl=client.get();
    if(!curl) return false;
    std::unique_ptr<char,decltype(&curl_free)> msg(curl_easy_escape(curl,text.c_str(),0),curl_free);
    std::unique_ptr<char,decltype(&curl_free)> token(curl_easy_escape(curl,key,0),curl_free);
    if(!msg || !token) return false;
    std::string body=std::string("apikey=")+token.get()+"&mobile="+phone+"&text="+msg.get();
    std::string result;
    curl_easy_setopt(curl,CURLOPT_URL,"https://sms.yunpian.com/v2/sms/single_send.json");
    curl_easy_setopt(curl,CURLOPT_POSTFIELDS,body.c_str());
    curl_easy_setopt(curl,CURLOPT_WRITEFUNCTION,appendSmsResponse);
    curl_easy_setopt(curl,CURLOPT_WRITEDATA,&result);
    curl_easy_setopt(curl,CURLOPT_TIMEOUT,8L);
    curl_easy_setopt(curl,CURLOPT_NOSIGNAL,1L);
    long status=0;
    if(curl_easy_perform(curl)!=CURLE_OK ||
       curl_easy_getinfo(curl,CURLINFO_RESPONSE_CODE,&status)!=CURLE_OK || status!=200) return false;
    auto reply=biteutil::JSON::unserialize(result);
    return reply && reply->isObject() && (*reply)["code"].isInt() && (*reply)["code"].asInt()==0;
}
}
