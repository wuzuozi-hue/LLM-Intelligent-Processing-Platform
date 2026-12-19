# LLM 智能处理平台

[![License](https://img.shields.io/badge/license-MulanPSL--2.0-176965)](LICENSE)
[![C++17](https://img.shields.io/badge/C%2B%2B-17-00599C)](chat2Data/CMakeLists.txt)
[![Python](https://img.shields.io/badge/Python-3.11%2B-3776AB)](chat2Data/model)
[![Docker Compose](https://img.shields.io/badge/Docker-Compose%20v2-2496ED)](chat2Data/compose.local.yml)

上传 Excel，用中文提问，查看统计图和生成它的 SQL。项目基于 [Chat2Data](https://gitee.com/zhibite-edu/chat2data-tech) 二次开发，适合学习 C++ 微服务如何与大语言模型协作完成一次数据分析。

[快速开始](#快速开始) · [架构](#架构) · [本地搭建](本地搭建.md) · [开发手册](output/pdf/从零开发手册-模型实战版.pdf) · [参与贡献](CONTRIBUTING.md) · [开源声明](NOTICE.md)

## 用四笔订单验证结果

把 [订单.xlsx](练习数据/订单.xlsx) 上传到「智能 Excel 助手」，在同一会话依次提问。杭州两笔订单为 120 和 80，上海两笔为 90 和 0。

| 提问 | 杭州 | 上海 | 核对要点 |
| --- | ---: | ---: | --- |
| 按城市汇总销售金额，从高到低排序，生成柱状图 | 200 | 90 | 合计 290 |
| 按城市计算平均金额，用饼图展示 | 100 | 45 | 零元订单也参与平均 |
| 只统计金额大于 80 的订单，按城市汇总销售金额，生成柱状图 | 120 | 90 | 恰好 80 的订单被排除 |

![本地 Qwen 按城市汇总销售金额并展示柱状图](output/excel-ai.png)

<details>
<summary>查看追问、筛选和登录界面</summary>

![城市平均金额饼图](output/excel-followup.png)
![金额大于 80 的订单按城市汇总](output/excel-filter.png)
![登录方式](output/otp-login.png)

</details>

## 快速开始

### 只验证查询逻辑

安装 Git 和 Python 3.11 或更高版本，在终端运行以下命令。此步骤仅用 Python 标准库，无需 GPU、数据库服务或 API 密钥。

```bash
git clone https://github.com/wuzuozi-hue/LLM-Intelligent-Processing-Platform.git
cd LLM-Intelligent-Processing-Platform
python tests/test_model.py
```

离线用例覆盖字段校验、比较条件、查询行数限制、图表数据来源和模拟的 DeepSeek 请求。完整网页演示需要启动下列服务。

### 启动完整平台

1. 阅读 [本地搭建](本地搭建.md)，准备 Linux x86-64、Docker Compose v2、上游运行库、课程构建镜像和 SDK。仓库提供源码，不包含虚拟机、已编译服务和模型权重。
2. 配置模型入口。已验证的本地环境用 llama.cpp 运行 Qwen3 4B，通过 Python 适配器连接 C++ 服务。可按 [模型接入与验收](模型接入与验收.md) 切换到 DeepSeek。
3. 启动服务后访问 [本地工作台](http://127.0.0.1:8000/)，注册并用密码登录。上传示例文件后输入第一条问题，展开「查看 SQL 与查询结果」复核。

> Windows 的 `.cmd` 启动器依赖已经初始化的 Chat2DataLab 环境。全新电脑请先准备部署依赖。邮件和短信属于可选通道，不影响密码登录。

## 架构

```mermaid
flowchart LR
    Web["浏览器 · ECharts"] -->|HTTP| GW["GatewayService"]
    GW --> User["UserService"]
    User --> Notify["NotifyService"]
    User --> Redis["Redis"]
    GW --> File["FileService"]
    File --> DFS["FastDFS"]
    File --> Excel["ExcelParserService"]
    File --> MySQL["MySQL"]
    GW --> DB["dbService"]
    DB --> SQLite["SQLite"]
    GW --> AI["AIService"]
    AI --> Adapter["Python 模型适配器"]
    Adapter --> Local["Qwen3 / llama.cpp"]
    Adapter -. 可选 .-> Cloud["DeepSeek API"]
    AI --> MySQL
    GW -. 服务发现 .-> ETCD["etcd"]
    GW -->|SSE| Web
```

**模型负责选择统计方式，数据库负责计算数值。** 适配器把表结构和问题转换成结构化查询计划，校验表名、列名、聚合方式及筛选条件，再生成只读 SQL。C++ 服务执行查询，模型根据结果生成摘要并建议图表类型，前端使用查询结果绘图。

| 想了解什么 | 从哪里读 |
| --- | --- |
| Excel 如何上传、解析和保存 | [上传逻辑](chat2Data/bin/www/js/file.js) · [文件服务](chat2Data/svc_fileService) · [解析服务](chat2Data/svc_excelParserService) |
| 自然语言如何转换为 SQL | [模型适配器](chat2Data/model/bridge.py) · [AI 服务](chat2Data/svc_aiService) |
| 如何查看图表、追问和导出 | [对话](chat2Data/bin/www/js/chat.js) · [图表](chat2Data/bin/www/js/chart.js) |
| 如何验证邮箱与手机号 | [验证码登录](验证码登录.md) · [用户服务](chat2Data/svc_userService) · [通知服务](chat2Data/svc_notifyService) |
| 如何从零阅读项目 | [交互导图](项目思维导图.html)（下载后用浏览器打开） · [FreeMind 源文件](项目思维导图.mm) |

## 验证范围与限制

- **本地验证通过**：密码登录、Excel 上传预览、中文提问、聚合与单条件筛选、图表渲染、历史会话恢复。可查看 [浏览器测试](tests/excel-ai.cjs)。
- **模拟环境验证**：邮件和中国大陆手机号绑定、验证码登录使用隔离的 SMTP 与 HTTPS 收件端。真实发信、短信与付费 DeepSeek 推理需要自己的凭据，尚未完成线上验收。
- **查询范围**：单表分组、求和、均值、计数、极值和排名，最多返回 100 个分组。任意多表关联、复合筛选和写回暂不支持。自然语言可能被误解，请核对生成的 SQL。

## 数据与安全

默认面向本地教学环境。请更换示例密码，保持回环地址绑定，避免直接暴露网关。使用云模型时，问题、列名和查询结果会发送给服务商。处理敏感表格前请确认数据授权。`.env` 包含明文配置，请勿提交或分享。

## 开源声明

本项目遵循 [木兰宽松许可证，第 2 版](LICENSE)（`MulanPSL-2.0`）。感谢上游 Chat2Data 教学项目及开源社区。上游版本、二次开发范围和第三方许可见 [NOTICE.md](NOTICE.md)。欢迎按 [贡献指南](CONTRIBUTING.md) 提交问题与改进。
