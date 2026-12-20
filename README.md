# 智能数据处理平台 · Chat2Data

[![License](https://img.shields.io/badge/license-MulanPSL--2.0-176965)](LICENSE)
[![C++17](https://img.shields.io/badge/C%2B%2B-17-00599C)](chat2Data/CMakeLists.txt)
[![Python](https://img.shields.io/badge/Python-3.11%2B-3776AB)](chat2Data/model)
[![Docker Compose](https://img.shields.io/badge/Docker-Compose%20v2-2496ED)](chat2Data/compose.local.yml)

上传 Excel 或连接 MySQL、SQLite，用中文提问，在同一会话里追问、筛选并生成图表。展开图表下方的 SQL 和结果集，可以核对每个数值是怎样算出来的。

项目基于 [Chat2Data](https://gitee.com/zhibite-edu/chat2data-tech) 开发。C++ 微服务处理文件、调度和查询，Python 适配器将自然语言转换为受约束的统计计划。模型负责理解问题和撰写摘要，图表数值直接来自数据库。

[快速开始](#快速开始) · [架构](#架构) · [升级清单与实测](升级清单.md) · [本地搭建](本地搭建.md) · [开发手册](output/pdf/从零开发手册-模型实战版.pdf) · [开源声明](NOTICE.md)

## 用四笔订单验证结果

把 [订单.xlsx](练习数据/订单.xlsx) 上传到「智能 Excel 助手」，在同一会话依次提问。杭州两笔订单为 120 和 80，上海两笔为 90 和 0。

| 提问 | 杭州 | 上海 | 核对要点 |
| --- | ---: | ---: | --- |
| 按城市汇总销售金额，从高到低排序，生成柱状图 | 200 | 90 | 合计 290 |
| 按城市计算平均金额，用饼图展示 | 100 | 45 | 零元订单也参与平均 |
| 只统计金额大于 80 的订单，按城市汇总销售金额，生成柱状图 | 120 | 90 | 恰好 80 的订单被排除 |

**再问一次第三题，怎样判断缓存是否生效？** 在没有其他请求的本地 Qwen 环境中，观察 [模型指标](http://127.0.0.1:11545/metrics) 的 `analysis_requests_total`。首次查询通常需要规划和总结两次调用，重复提问实测只增加一次。数据库仍重新执行查询，只有当问题、SQL、结果及相关上下文匹配时，才复用报告。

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
python -B -m unittest discover -s tests -p "test_*.py"
```

15 项 Python 离线测试覆盖字段与筛选校验、工具调用纠错、追问条件继承、图表数据来源、流式输出和取消等行为。完整网页演示还需要启动后端和模型服务。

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
    File -->|异步导入与重试| Redis
    File -->|工作表入库| DB["dbService"]
    GW -->|数据预览| DB
    DB --> SQLite["SQLite"]
    DB --> MySQL["MySQL"]
    GW --> AI["AIService"]
    AI -->|执行只读查询| DB
    AI -->|限流与报告缓存| Redis
    AI --> Adapter["Python 模型适配器"]
    Adapter --> Local["Qwen3 / llama.cpp"]
    Adapter -. 可选 .-> Cloud["DeepSeek API"]
    GW -. 服务发现 .-> ETCD["etcd"]
    GW -->|SSE| Web
```

### 一次分析如何完成

1. **异步导入**。浏览器提交文件后收到 HTTP 202，随后轮询导入状态。文件服务保存原文件，按工作表解析并交给数据库服务入库。Redis 有序集合记录待处理任务，Lua 脚本原子认领。失败后间隔 2 秒、4 秒重试，连续三次失败进入 `imports:dead`。
2. **请求调度**。AI 服务使用 3 个工作线程和 12 个等待位，每用户最多 2 个在途任务。同一会话一次处理一个请求，避免并发追问打乱历史。等待超过 30 秒的任务在出队时被拒绝。
3. **工具调用与追问**。模型可用 `schema` 核对列名，用 `aggregate` 提交统计参数，最多三轮。追问“那平均值呢”时可以沿用分组和筛选条件。表结构发生变化时，系统提示重新说明统计条件。
4. **查询与绘图**。Python 校验字段并生成 SQL，C++ 按受限语法检查查询和表范围。外接 SQLite 文件以只读方式打开，外接 MySQL 会话使用只读事务。数据库返回数据行，模型生成摘要和图表标题。
5. **报告复用与响应**。进程内 LRU 保留 128 条报告，过期时间为 45 秒，Redis 保留约 5 分钟。同一进程内相同键的并发请求共享生成结果。普通对话可逐块返回，结构化计划和报告需通过完整性校验后再返回。

### 源码导航

| 想了解什么 | 从哪里读 |
| --- | --- |
| Excel 如何上传、解析和保存 | [上传逻辑](chat2Data/bin/www/js/file.js) · [文件服务](chat2Data/svc_fileService) · [解析服务](chat2Data/svc_excelParserService) |
| 自然语言如何转换为 SQL | [模型适配器](chat2Data/model/bridge.py) · [AI 服务](chat2Data/svc_aiService) |
| 如何限制并发和排队 | [工作线程池](chat2Data/common/workPool.h) · [用户限流与会话控制](chat2Data/svc_aiService/aiBusiness.cc) |
| 如何拦截非法查询 | [SQL 语法检查](chat2Data/common/analysisSql.h) · [数据库服务](chat2Data/svc_dbService/dbBusiness.cc) |
| 重复请求如何复用报告 | [缓存键及调用位置](chat2Data/svc_aiService/aimessageHandler.cc) · [两级缓存](chat2Data/svc_aiService/summaryCache.h) |
| 如何处理断线与统计模型调用 | [中继](chat2Data/model/relay.py) · [请求调度与指标](chat2Data/model/runtime.py) |
| 如何查看图表、追问和导出 | [对话](chat2Data/bin/www/js/chat.js) · [图表](chat2Data/bin/www/js/chart.js) |
| 如何验证邮箱与手机号 | [验证码登录](验证码登录.md) · [用户服务](chat2Data/svc_userService) · [通知服务](chat2Data/svc_notifyService) |
| 如何从零阅读项目 | [交互导图](项目思维导图.html)（下载后用浏览器打开） · [FreeMind 源文件](项目思维导图.mm) |

## 验证范围与限制

| 验证方式 | 操作与预期 |
| --- | --- |
| C++ 单元测试 | Linux 下运行 `g++ -std=c++17 -pthread tests/analysis_test.cc -o /tmp/analysis_test && /tmp/analysis_test`，检查队列拒绝、过期、停机排空和 SQL 限制。 |
| 浏览器联调 | 启动本地 Qwen 与平台，安装 Playwright 并准备 Chrome，运行 `node tests/excel-ai.cjs --repeat`。使用 Edge 时将环境变量 `LAB_BROWSER` 设为 `msedge`。 |
| 导入故障复现 | 在隔离测试环境安装 openpyxl，运行 `python tests/smoke.py --retry`，观察同名映射冲突引发的重试和最终失败。 |
| 查询基准 | `python tests/bench_analysis.py --workers 4` 测量 SQL 生成和内存 SQLite 查询耗时，不包含网络或模型推理。 |

联调脚本默认访问本机 8000 端口，可通过 `LAB_PORT` 修改。脚本会创建测试账号，建议在隔离环境运行。缓存测试期间应避免其他请求干扰指标。详见[升级清单](升级清单.md)。


- **本地验证通过**：密码登录、Excel 上传预览、中文提问、聚合与单条件筛选、图表渲染、历史会话恢复。可查看 [浏览器测试](tests/excel-ai.cjs)。
- **模拟环境验证**：邮件和中国大陆手机号绑定、验证码登录使用隔离的 SMTP 与 HTTPS 收件端。真实发信、短信与付费 DeepSeek 推理需要自己的凭据，尚未完成线上验收。
- **查询范围**：单表分组、求和、均值、计数、极值和排名，最多返回 100 个分组。任意多表关联、复合筛选和写回暂不支持。自然语言可能被误解，请核对生成的 SQL。

## 数据与安全

导入队列依赖 Redis 的持久化配置。超长任务可能被重新认领，跨库操作没有恰好一次保证。外接数据库建议使用仅有查询权限的账号。

默认面向本地教学环境。请更换示例密码，保持回环地址绑定，避免直接暴露网关。使用云模型时，问题、列名和查询结果会发送给服务商。处理敏感表格前请确认数据授权。`.env` 包含明文配置，请勿提交或分享。

## 开源声明

本项目遵循 [木兰宽松许可证，第 2 版](LICENSE)（`MulanPSL-2.0`）。感谢上游 Chat2Data 教学项目及开源社区。上游版本、二次开发范围和第三方许可见 [NOTICE.md](NOTICE.md)。欢迎按 [贡献指南](CONTRIBUTING.md) 提交问题与改进。
