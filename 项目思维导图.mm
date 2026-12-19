<?xml version='1.0' encoding='utf-8'?>
<map version="1.0.1">
  <node TEXT="Chat2Data · 从零开发">
    <node TEXT="01 需求与最小样例" POSITION="left" FOLDED="true">
      <node TEXT="用一张订单表定义成功 · 先手算再写代码" />
      <node TEXT="起点">
        <node TEXT="让用户上传订单、预览明细、按城市汇总金额，再下载报告。先用同目录的练习文件核对结果。" />
      </node>
      <node TEXT="实现">
        <node TEXT="杭州两笔 120 和 80，上海两笔 90 和 0。期望杭州 200、上海 90，总计 290。零是有效数字，不能当作空值。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="拆成三次交付。第一轮能登录并看表，第二轮能查询并导出，第三轮才接入自然语言。模型不可用时，前两轮仍能独立验收。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="用一句话讲出用户输入、系统处理、可检查的输出，再看课件简易版与完整版的差别。" />
      </node>
      <node TEXT="课件 01–04  /  chat2ExcelEasy/" />
    </node>
    <node TEXT="02 架构与服务拆分" POSITION="left" FOLDED="true">
      <node TEXT="谁负责处理请求 · 浏览器只访问网关" />
      <node TEXT="起点">
        <node TEXT="浏览器加载静态网页，通过 HTTP 发送 JSON 或文件字节。GatewayService 用 cpp-httplib 绑定路由，校验会话后找到目标服务。" />
      </node>
      <node TEXT="实现">
        <node TEXT="六个内部服务各管一件事。User 管身份，Notify 管邮件，File 管文件流程，ExcelParser 读工作簿，Database 管连接和 SQL，AI 管对话和分析。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="etcd 保存服务地址。常规内部调用通过 Protobuf 定义消息、bRPC 发起调用。AI 流式接口另走 HTTP 分块转发。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="在 bindRoutes 找到 /api/file/preview，顺着处理函数找到 validateSession 和 FileService。试着解释网关正常时文件接口为何仍可能失败。" />
      </node>
      <node TEXT="课件 05、09  /  chat2Data/svc_gatewayService/gatewayServiceImpl.cc" />
    </node>
    <node TEXT="03 接口与标识符" POSITION="left" FOLDED="true">
      <node TEXT="先约定数据，再分头写 · 理清五种 ID" />
      <node TEXT="起点">
        <node TEXT="requestId 区分请求。sessionId 对应登录身份。fileId 对应上传资源。connectionId 对应数据库连接，部分接口发送时叫 dbConnectId。chatSessionId 才是聊天上下文。" />
      </node>
      <node TEXT="实现">
        <node TEXT="先画出请求和响应，再在 proto/ 定义内部消息与服务方法。网关负责把 JSON 字段转为 RPC 参数，并把返回值映射到 errorCode、errorMsg、result。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="例如预览请求使用 POST /api/file/preview，携带 requestId、sessionId、fileId、pageNumber、pageSize。页面读取 result.excelData.sheets。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="用浏览器网络面板找一次预览请求，检查 HTTP 状态和 errorCode。不要将真实会话标识贴进笔记或截图。" />
      </node>
      <node TEXT="课件 06、11  /  chat2Data/proto/fileService.proto" />
    </node>
    <node TEXT="04 表结构与存储" POSITION="left" FOLDED="true">
      <node TEXT="原文件、表数据和缓存放哪里 · 沿 fileId 追踪数据" />
      <node TEXT="起点">
        <node TEXT="在 MySQL 的 chat2Data 库创建 tbl_user、tbl_session、tbl_fileInfo、tbl_worksheet、tbl_chatSession。ODB 将 C++ 实体映射到表，Data 层封装读写。" />
      </node>
      <node TEXT="实现">
        <node TEXT="FastDFS 保存原文件，Tracker 协调存储节点，Storage 保存字节。文件记录关联存储标识，工作表映射关联用于查询的表。预览读取表数据，原样下载读取文件。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="Redis 缓存会话等热点记录。对照 data/sessionData.cc 的 setex、get、del 看写入、过期与失效。etcd 只负责服务发现。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="打开 data/sql 中 2 至 6 号文件核对字段和索引。部分脚本含 DROP TABLE，只在全新环境初始化，已有数据应使用迁移。" />
      </node>
      <node TEXT="课件 07  /  chat2Data/data/sql/" />
    </node>
    <node TEXT="05 搭建开发环境" POSITION="left" FOLDED="true">
      <node TEXT="让第一段 C++ 跑起来 · 从单个服务开始" />
      <node TEXT="起点">
        <node TEXT="先用 Git 获取教学仓库并定位 chat2Data。准备 Linux x86-64、C++17、CMake、Protobuf、OpenSSL、ODB、课程脚手架及依赖。完整编译还需 OpenXLSX 和 AI SDK 等。" />
      </node>
      <node TEXT="实现">
        <node TEXT="从 common/ 写日志、错误码和工具，proto/ 生成消息代码，data/ 生成持久化代码，再把各服务链接成 bin/ 下的可执行文件。先跑通用户服务，再逐个接入。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="每个服务可从 main.cc 读起。跟到 Server 初始化、ServiceImpl 接口转换、Business 业务规则，再找 Data 或其他 RPC。按此顺序给新接口加日志和测试。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="本机运行“编译全部服务.cmd”。脚本校验依赖，调用 Linux 中的 CMake 构建七个可执行文件，做 SMTP 回环和动态链接检查，再打包镜像。详见本地搭建.md。" />
      </node>
      <node TEXT="课件 08–10  /  chat2Data/CMakeLists.txt" />
    </node>
    <node TEXT="06 前端页面与状态" POSITION="left" FOLDED="true">
      <node TEXT="从空白页搭到可操作界面 · HTML → CSS → JS" />
      <node TEXT="起点">
        <node TEXT="先写 register.html、login.html、index.html。将主页面分为导航、文件或表格预览、聊天输入和结果区。用 css/style.css 控制伸缩、滚动、选中与空状态。" />
      </node>
      <node TEXT="实现">
        <node TEXT="原生 JavaScript 按加载顺序协作。config.js 定义同源地址和 APP_STATE，auth.js 管登录，api.js 包装请求，main.js 初始化和切页，file.js 画工作表。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="chat.js 处理流式消息，chart.js 使用 ECharts 绘图，report.js 负责本页统计与导出。每次先更新状态再渲染，列表要考虑空数据、加载中和错误。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="改 css/report.css 的按钮颜色，运行仅更新前端.cmd，刷新看变化。再从“我的文件”切回聊天，检查数据与会话是否跟随页面。" />
      </node>
      <node TEXT="课件 06、20 配套  /  chat2Data/bin/www/index.html" />
    </node>
    <node TEXT="07 用户与邮件" POSITION="right" FOLDED="true">
      <node TEXT="一次登录怎么变成多次访问 · 注册 → 登录 → 校验" />
      <node TEXT="起点">
        <node TEXT="前端校验输入并调用 /api/user/register。用户服务检查用户信息，使用随机盐和 bcrypt 散列密码。此处已改用 RAND_bytes 和 crypt_gensalt_rn 生成合法盐。" />
      </node>
      <node TEXT="实现">
        <node TEXT="密码登录走 /api/user/passwd/login。SessionManager 创建 sessionId，持久化登录状态。浏览器保存标识，网关在后续业务请求中验证。退出后要清理登录状态。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="验证码走 /api/user/code。通知服务将任务交给 emailWorker，再由发送器联系 SMTP。队列接收、SMTP 接受、最终收件是三个不同状态。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="密码登录即可练习。配置 SMTP 后输入“发送上次报告到我的邮箱”提交最近的分析摘要。邮件草稿另由本机客户端处理。" />
      </node>
      <node TEXT="课件 12–13  /  chat2Data/svc_userService/userBusiness.cc" />
    </node>
    <node TEXT="08 Excel 与文件" POSITION="right" FOLDED="true">
      <node TEXT="上传为何要分两次 · 文件 ID → 原件 → 表" />
      <node TEXT="起点">
        <node TEXT="FileAPI 先向 /api/file/upload/info 提交文件名、扩展名和大小，取得 fileId。接着 POST /api/file/upload 发送二进制内容。此时要分别处理元信息成功和字节上传失败。" />
      </node>
      <node TEXT="实现">
        <node TEXT="FileBusiness::uploadExcelFile 写 FastDFS，调用 ExcelParserService。excelParser.cc 用 OpenXLSX 读取工作表，文件服务保存工作表映射并协调数据库服务写入表数据。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="预览根据 fileId 找到映射后分页读表，file.js 的 switchSheet 渲染表头、行号和单元格。下载则获取原件，用逐字节比较验证完整性。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="打开练习文件，在预览区点击“当前页统计”。确认金额合计 290、最小 0。超过一页时请分别检查页码，本地统计只看当前页。" />
      </node>
      <node TEXT="课件 14–15  /  chat2Data/svc_fileService/fileBusiness.cc" />
    </node>
    <node TEXT="09 数据库连接与查询" POSITION="right" FOLDED="true">
      <node TEXT="让同一套界面能看两种库 · 连接 → 列表 → 分页" />
      <node TEXT="起点">
        <node TEXT="MySQL 路径提交连接配置，SQLite 路径先调用 /api/file/sqlite/upload 获取 fileId，再 POST /api/db/connect。使用练习库，真实业务库优先提供只读账号。" />
      </node>
      <node TEXT="实现">
        <node TEXT="dbConnMgr.cc 管理连接。连接成功后通过 GET /api/db/tables 拉表名，POST /api/db/table/data 提交 dbConnectId、tableName、页码和页大小。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="前端把 tableSchema.columnInfo 显示成列，把 tableSchema.tableData.rows 显示成行。切表要重置分页。结束时调用 /api/db/disconnect 释放连接。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="连接练习目录的 orders.db，选择 orders。预览应含四行。拿它与 Excel 结果对比，两条入口在显示层都能用“当前页统计”。" />
      </node>
      <node TEXT="课件 16–17  /  chat2Data/svc_dbService/dbBusiness.cc" />
    </node>
    <node TEXT="10 模型、SQL 与流式响应" POSITION="right" FOLDED="true">
      <node TEXT="一句问题如何变成图表 · 两次模型调用的分工" />
      <node TEXT="起点">
        <node TEXT="用户上传工作簿后自动创建会话。chat.js 发送问题到 /api/ai/sendStreamMessage。C++ 的 AIMessageHandler 取得工作表对应表名、列结构等，通过模型适配器开始第一轮推理。" />
      </node>
      <node TEXT="实现">
        <node TEXT="model/bridge.py 提取列名并给表编号。模型从问题中选出分组、指标与统计方式。程序校验这些选择并生成只读 SQL，再由 common/sqlValidator.cc 检查，交给数据库服务执行。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="第二轮将查询结果交给模型，生成总结和绘图建议。C++ 使用数据库返回的真实行填充图表数据，通过 SSE 分阶段交给浏览器。chart.js 调用 ECharts。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="本地 Qwen3 4B 已跑通。问“按城市汇总销售金额，从高到低排序，生成柱状图”，再问“按城市计算平均金额，用饼图展示”。展开 SQL 核对。切换 DeepSeek 需要密钥。" />
      </node>
      <node TEXT="课件 18–20  /  chat2Data/svc_aiService/aimessageHandler.cc" />
    </node>
    <node TEXT="11 网关集成与部署" POSITION="right" FOLDED="true">
      <node TEXT="按依赖顺序启动 · 7 个应用 + 5 个基础容器" />
      <node TEXT="起点">
        <node TEXT="Compose 准备 MySQL、Redis、etcd、FastDFS Tracker 与 Storage。MySQL 在空卷初始化建库建表。网关在虚拟机监听映射端口，Windows 通过 SSH 隧道访问 127.0.0.1:8000。" />
      </node>
      <node TEXT="实现">
        <node TEXT="重启先停应用，等旧 etcd 注册过期。启动 AI、Database、ExcelParser、Notify、User 并等待注册，然后启动 File，最后启动 Gateway。否则可能拿到过期地址。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="日常使用“打开 Chat2Data.cmd”。页面改动用“仅更新前端.cmd”。C++ 改动用“编译全部服务.cmd”。用户、文件等元数据在 MySQL，模型会话 SQLite 在虚拟机的 state/ai 中。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="看 /health 后再测昵称接口、文件和数据库。若网关可访问却返回 503，检查目标服务日志与 etcd 注册。容器运行状态只能说明进程还在。" />
      </node>
      <node TEXT="课件 20–21  /  chat2Data/start-local.sh" />
    </node>
    <node TEXT="12 验收、交付与扩展" POSITION="right" FOLDED="true">
      <node TEXT="如何证明项目真的能用 · 接口 → 页面 → 故障恢复" />
      <node TEXT="起点">
        <node TEXT="tests/smoke.py 创建随机测试用户，登录并获取模型列表。生成 Excel 上传、预览、比对下载内容，再生成 SQLite 数据，连接、列出表、读取 42，最后清理文件并登出。" />
      </node>
      <node TEXT="实现">
        <node TEXT="加 --ui 由 Chrome 验证页面统计和导出。tests/excel-ai.cjs 再走真实登录、上传、自然语言提问两轮，检查 SQL、柱状图、饼图和历史消息。" />
      </node>
      <node TEXT="衔接">
        <node TEXT="课程仓库提供主要业务代码。本机补充七服务源码构建、启动恢复、注册修复、模型适配、统计导出和测试。外部 DeepSeek 与真实 SMTP 投递需要各自凭据。" />
      </node>
      <node TEXT="动手验证">
        <node TEXT="先手算每座城市的合计和平均值，再核对查询结果和图表。模型支持单表统计。遇到未支持的问题时，请核对 SQL 中分组和指标是否符合原意。" />
      </node>
      <node TEXT="课件 21、附录  /  tests/smoke.py" />
    </node>
  </node>
</map>