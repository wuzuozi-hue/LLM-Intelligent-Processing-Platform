#include <regex>
#include <crypt.h>
#include <openssl/rand.h>
#include <bite_scaffold/log.h>
#include <bite_scaffold/util.h>

#include "userBusiness.h"
#include "../proto/protoCode/notifyService.pb.h"
#include "../proto/protoCode/dbService.pb.h"
#include "../common/utils.h"
#include "../common/errorHandler.h"



namespace userService {
static bool validMail(const std::string&);

UserBusiness::UserBusiness(std::shared_ptr<SessionManager> sessionManager,
                          std::shared_ptr<VerifyCodeData> verifyCodeData,
                          std::shared_ptr<UserData> userData,
                          biterpc::SvcChannels::ptr svcChannels)
    : _sessionManager(sessionManager)
    , _verifyCodeData(verifyCodeData)
    , _userData(userData)
    , _svcChannels(svcChannels) {
}

// 检测用户昵称是否唯一
bool UserBusiness::isNicknameUnique(const std::string& nickname) {
    return !_userData->existNicknameInDb(nickname);
}
// 检测用户邮箱是否唯一
bool UserBusiness::isEmailUnique(const std::string& email) {
    return !_userData->existEmailInDb(email);
}
// 注册用户
std::string UserBusiness::registerUser(const std::string& nickname,
                                       const std::string& email,
                                       const std::string& password) {
    if (!validMail(email)) throw chat2Data::Chat2DataException(chat2Data::ErrorCode::NOTIFY_EMAIL_INVALID);
    // 1. 创建UserInfo对象
    UserInfo user;
    user._userId = chat2Data::Utils::generateUuid();
    user._nickname = nickname;
    user._email = email;
    user._password = encryptPassword(password);
    user._status = UserStatus::Offline;
    // 2. 保存用户信息到数据库
    bool saveResult = _userData->saveUserToDb(user);
    if (!saveResult) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_SAVE_USER_INFO_FAILED);
    }

    INF("User registered: userId={}, nickname={}, email={}", user._userId, user._nickname, user._email);
    return user._userId;
}
// 昵称(密码)登录
std::string UserBusiness::loginWithPassword(const std::string& username,
                                           const std::string& password) {
    // 1. 用户通过昵称登录
    std::optional<UserInfo> userOpt = getUserByNickname(username);

    // 2. 用户通过邮箱登录
    if (!userOpt.has_value()) {
        userOpt = getUserByEmail(username);
    }

    if (!userOpt.has_value()) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_NOT_FOUND);
    }

    // 3. 提取用户信息
    UserInfo user = userOpt.value();
    // 4. 密码校验
    if (!verifyPassword(password, user._password)) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_LOGIN_FAILED);
    }

    // 5. 更新用户状态
    user._status = UserStatus::Online;
    // 6. 更新MySQL和Redis
    _userData->saveUserToDb(user);
    _userData->deleteUserCache(user._userId, user._nickname, user._email);

    // 7. 新建会话并返回
    std::string sessionId = _sessionManager->createSession(user._userId);

    INF("User logged in with password: userId={}, sessionId={}", user._userId, sessionId);
    return sessionId;
}

using EC = chat2Data::ErrorCode;
using Failure = chat2Data::Chat2DataException;

static bool validMail(const std::string& address) {
    static const std::regex pattern(R"(^[a-zA-Z0-9.!#$%&'*+/=?^_{}|~-]+@[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$)");
    return address.size()<=254 && std::regex_match(address,pattern);
}

static bool isPhone(const std::string& target) {
    static const std::regex phone("^1[3-9][0-9]{9}$");
    if (target.find('@')!=std::string::npos) {
        if (!validMail(target)) throw Failure(EC::NOTIFY_EMAIL_INVALID);
        return false;
    }
    if (!std::regex_match(target,phone)) throw Failure(EC::PHONE_INVALID);
    return true;
}

static std::string randomCode() {
    std::string code;
    while (code.size()<6) {
        unsigned char byte;
        if (RAND_bytes(&byte,1)!=1) throw Failure(EC::USER_SAVE_VERIFY_CODE_FAILED);
        if (byte<250) code.push_back('0'+byte%10);
    }
    return code;
}

std::string UserBusiness::getVerifyCode(const std::string& email,const std::string& bindSession) {
    const bool sms=isPhone(email);
    std::string target=email;
    if (!bindSession.empty()) {
        if (!sms) throw Failure(EC::PHONE_INVALID);
        target="bind:"+_sessionManager->getUserIdBySessionId(bindSession)+":"+email;
    }
    auto configured=[](const char* name){
        const auto value=std::getenv(name);
        return value && *value;
    };
    if (sms && !configured("CHAT2DATA_SMS_ENABLED")) throw Failure(EC::SMS_UNAVAILABLE);
    if (!sms && !configured("CHAT2DATA_MAIL_URL")) throw Failure(EC::MAIL_UNAVAILABLE);
    std::string normalized=email;
    for (char& c:normalized) if (c>='A' && c<='Z') c+='a'-'A';
    if (!_verifyCodeData->allowSend(normalized)) throw Failure(EC::OTP_LIMIT);
    VerifyCodeInfo codeInfo;
    codeInfo._codeId = chat2Data::Utils::generateUuid();
    // Do not send to unregistered contacts or reveal whether they exist.
    std::string recipient=email;
    if (!sms) {
        auto account=getUserByEmail(email);
        if (!account || !validMail(account->_email)) return codeInfo._codeId;
        recipient=account->_email;
    } else if (bindSession.empty() && _verifyCodeData->phoneOwner(email).empty()) {
        return codeInfo._codeId;
    }
    codeInfo._email = target;
    codeInfo._verifyCode = randomCode();
    auto now = std::time(nullptr);
    codeInfo._createTime = std::to_string(now);

    // 3. 获取NotifyService的channel
    auto channel = _svcChannels->getNode(FLAGS_notify_service);
    if (!channel) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::NOTIFY_SEND_FAILED);
    }

    // 4. 创建发送验证码的rpc请求
    chat2Data::notifyService::SendVerifyCodeRequest request;
    request.set_request_id(codeInfo._codeId);
    request.set_email(recipient);
    request.set_code(codeInfo._verifyCode);

    // 5. 创建通知子服务的rpc客户端
    chat2Data::notifyService::SendVerifyCodeResponse response;
    brpc::Controller controller;
    chat2Data::notifyService::NotifyService_Stub stub(channel.get());

    // 6. 发起发送验证码的rpc调用
    controller.set_timeout_ms(11000);
    controller.set_max_retry(0);
    stub.SendVerifyCode(&controller, &request, &response, nullptr);

    // 7. 检测rpc调用是否成功
    if (controller.Failed()) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::NOTIFY_SEND_FAILED);
    }
    if (response.error_code() != 0) {
        throw chat2Data::Chat2DataException(static_cast<chat2Data::ErrorCode>(response.error_code()));
    }

    // 2. 保存验证码信息到缓存
    bool saveResult = _verifyCodeData->saveVerifyCodeToCache(codeInfo);
    if (!saveResult) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_SAVE_VERIFY_CODE_FAILED);
    }

    INF("Verification code queued");
    return codeInfo._codeId;
}

// 验证码登录
std::string UserBusiness::loginWithVerifyCode(const std::string& email,
                                              const std::string& codeId,
                                              const std::string& verifyCode, const std::string& bindSession) {
    const bool sms=isPhone(email);
    if (codeId.size()>100 || verifyCode.size()!=6) throw Failure(EC::USER_VERIFY_CODE_ERROR);
    std::string target=email, owner;
    if (!bindSession.empty()) {
        if (!sms) throw Failure(EC::PHONE_INVALID);
        owner=_sessionManager->getUserIdBySessionId(bindSession);
        target="bind:"+owner+":"+email;
    }
    if (!_verifyCodeData->consume(codeId,target,verifyCode))
        throw Failure(EC::USER_VERIFY_CODE_ERROR);
    if (!bindSession.empty()) {
        if (!_verifyCodeData->bindPhone(email,owner)) throw Failure(EC::PHONE_CONFLICT);
        return bindSession;
    }
    auto userOpt = sms ? getUserByUserId(_verifyCodeData->phoneOwner(email)) : getUserByEmail(email);
    if (!userOpt.has_value()) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_NOT_FOUND);
    }

    // 5. 提取用户信息结构
    UserInfo user = userOpt.value();
    // 6. 修改用户状态
    user._status = UserStatus::Online;
    // 7. 更新数据库
    _userData->saveUserToDb(user);
    _userData->deleteUserCache(user._userId, user._nickname, user._email);

    // 8. 新建会话
    std::string sessionId = _sessionManager->createSession(user._userId);
    return sessionId;
}
// 会话登录
bool UserBusiness::loginWithSession(const std::string& sessionId) {
    // 1. 通过会话Id获取会话信息
    std::string userId = _sessionManager->getUserIdBySessionId(sessionId);

    // 2. 通过会话Id获取用户信息
    std::optional<UserInfo> userOpt = getUserByUserId(userId);

    if (!userOpt.has_value()) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_NOT_FOUND);
    }

    // 3. 从结果中提取用户信息
    UserInfo user = userOpt.value();
    // 4. 更新用户状态为登录
    user._status = UserStatus::Online;
    // 5. 更新MySQL和Redis
    _userData->saveUserToDb(user);
    _userData->deleteUserCache(user._userId, user._nickname, user._email);

    INF("User logged in with session: userId={}, sessionId={}", user._userId, sessionId);
    return true;
}
// 退出登录
bool UserBusiness::logout(const std::string& sessionId) {
    // 1. 通过会话Id获取用户Id
    std::string userId = _sessionManager->getUserIdBySessionId(sessionId);

    // 2. 通过用户Id获取用户信息
    std::optional<UserInfo> userOpt = getUserByUserId(userId);

    if (!userOpt.has_value()) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_NOT_FOUND);
    }

    // 3. 从查询结果中提取用户信息结构
    UserInfo user = userOpt.value();
    // 4. 修改用户状态为离线
    user._status = UserStatus::Offline;
    // 5. 更新MySQL和Redis
    _userData->saveUserToDb(user);
    _userData->deleteUserCache(user._userId, user._nickname, user._email);

    // 6. 删除会话
    _sessionManager->deleteSession(sessionId);

    // 7. 删除用户创建的所有数据库连接
    deleteUserAllConns(user._userId);

    INF("User logged out: userId={}, sessionId={}", user._userId, sessionId);
    return true;
}

void UserBusiness::deleteUserAllConns(const std::string& userId) {
    // 1. 获取数据库服务通道
    auto dbChannel = _svcChannels->getNode(FLAGS_db_service);
    if (!dbChannel) {
        WRN("Failed to get DatabaseService channel when deleting user all connections, userId: {}", userId);
        return;
    }

    // 2. 构造RPC请求
    std::string requestId = chat2Data::Utils::generateUuid();
    INF("Request ID: {}", requestId);
    chat2Data::DatabaseService::DeleteUserAllConnRequest request;
    request.set_request_id(requestId);
    request.set_user_id(userId);

    // 3. 创建RPC客户端
    chat2Data::DatabaseService::DeleteUserAllConnResponse response;
    brpc::Controller controller;
    chat2Data::DatabaseService::DatabaseService_Stub dbStub(dbChannel.get());

    // 4. 发送RPC请求
    dbStub.DeleteUserAllConn(&controller, &request, &response, nullptr);

    // 5. 检测RPC请求是否成功执行
    if (controller.Failed()) {
        WRN("DeleteUserAllConn RPC failed: {}, userId: {}", controller.ErrorText(), userId);
        return;
    }
    if (response.error_code() != 0) {
        WRN("DeleteUserAllConn failed with error: {}, userId: {}", response.error_msg(), userId);
        return;
    }

    INF("Successfully deleted all database connections for user: userId={}", userId);
}

UserInfo UserBusiness::getUserInfo(const std::string& sessionId) {
    // 1. 通过会话id获取用户id
    std::string userId = _sessionManager->getUserIdBySessionId(sessionId);

    INF("Session userId: {}", userId);
    if (userId.empty()) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_SESSION_INVALID);
    }

    // 2. 通过用户id获取用户信息
    std::optional<UserInfo> userOpt = getUserByUserId(userId);

    if (!userOpt.has_value()) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_NOT_FOUND);
    }

    // 3. 结果返回
    INF("Get user info: userId={}", userId);
    return userOpt.value();
}

// 检查会话是否有效
bool UserBusiness::isSessionValid(const std::string& sessionId, std::string& userId) {
    // 1. 通过会话id获取userId
    userId = _sessionManager->getUserIdBySessionId(sessionId);

    // 2. 通过userId获取用户信息
    std::optional<UserInfo> userOpt = getUserByUserId(userId);
    if (!userOpt.has_value()) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_NOT_FOUND);
    }
    // 3. 检查用户状态是否为在线
    return userOpt.value()._status == UserStatus::Online;
}

std::string UserBusiness::encryptPassword(const std::string& password) {
    unsigned char entropy[16];
    char salt[CRYPT_GENSALT_OUTPUT_SIZE];
    if (RAND_bytes(entropy, sizeof(entropy)) != 1 ||
        crypt_gensalt_rn("$2b$", 10, reinterpret_cast<const char*>(entropy),
                         sizeof(entropy), salt, sizeof(salt)) == nullptr) {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_PASSWORD_ENCRYPT_ERROR);
    }

    crypt_data data{};
    const char* hashed = crypt_r(password.c_str(), salt, &data);
    if (hashed == nullptr || hashed[0] == '*') {
        throw chat2Data::Chat2DataException(chat2Data::ErrorCode::USER_PASSWORD_ENCRYPT_ERROR);
    }

    return std::string(hashed);
}

bool UserBusiness::verifyPassword(const std::string& password, const std::string& encrypted) {
    struct crypt_data data;
    memset(&data, 0, sizeof(data));
    // 使用用户输入的密码 + 数据库中加密之后的哈希字符串来重新加密
    char* hashed = crypt_r(password.c_str(), encrypted.c_str(), &data);
    if (hashed == nullptr || hashed[0] == '*') {
        return false;
    }

    // 使用数据库中存储的密码加密之后的哈希字符串直接和重新加密后的字符串进行比较，判断哈希值是否一致
    return strcmp(hashed, encrypted.c_str()) == 0;
}

std::optional<UserInfo> UserBusiness::getUserByUserId(const std::string& userId) {
    std::optional<UserInfo> userOpt = _userData->getUserFromCacheByUserId(userId);
    if (!userOpt.has_value()) {
        userOpt = _userData->getUserByUserIdFromDb(userId);
        if (userOpt.has_value()) {
            _userData->saveUserToCache(userOpt.value());
        }
    }
    return userOpt;
}

std::optional<UserInfo> UserBusiness::getUserByNickname(const std::string& nickname) {
    std::optional<UserInfo> userOpt = _userData->getUserFromCacheByNickname(nickname);
    if (!userOpt.has_value()) {
        userOpt = _userData->getUserByNicknameFromDb(nickname);
        if (userOpt.has_value()) {
            _userData->saveUserToCache(userOpt.value());
        }
    }
    return userOpt;
}

std::optional<UserInfo> UserBusiness::getUserByEmail(const std::string& email) {
    std::optional<UserInfo> userOpt = _userData->getUserFromCacheByEmail(email);
    if (!userOpt.has_value()) {
        userOpt = _userData->getUserByEmailFromDb(email);
        if (userOpt.has_value()) {
            _userData->saveUserToCache(userOpt.value());
        }
    }
    return userOpt;
}

} // namespace userService
