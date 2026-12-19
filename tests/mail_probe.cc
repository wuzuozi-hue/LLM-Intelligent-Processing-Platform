#include <bite_scaffold/log.h>
#include "notifyBusiness.h"

int main() {
    bitelog::log_settings log{};
    log.async = false;
    log.level = 2;
    log.format = "%v";
    bitelog::bitelog_init(log);
    notifyService::mail_settings settings{"", "", "smtp://127.0.0.1:15252", "training@example.invalid"};
    notifyService::NotifyBusiness notify(settings);
    notify.start();
    notify.sendVerifyCodeEmail("recipient@example.invalid", "123456");
    notify.sendNormalEmail("recipient@example.invalid", "Report", "Chat2Data SMTP probe");
    notify.stop();
}
