# 开源与来源声明

本仓库是独立维护的教学项目衍生版本，基于 [zhibite-edu/chat2data-tech](https://gitee.com/zhibite-edu/chat2data-tech) 的 [624ee46](https://gitee.com/zhibite-edu/chat2data-tech/commit/624ee4623affeb5dc8c375afd1382f05e6628822) 整理。上游项目、作者及贡献者的版权、商标、专利和免责声明予以保留。本项目不代表上游机构或模型服务商。

## 许可范围

上游软件及本仓库新增的代码和文档按 [木兰宽松许可证，第 2 版](LICENSE)（SPDX 标识 `MulanPSL-2.0`）提供，另有标注的第三方内容遵循各自的许可证。使用、修改和再分发时请遵守许可证全文，随副本附上许可证并保留相关声明。软件按现状提供，不承诺数据分析的准确性或特定用途的适用性。

## 修改与分发范围

上游提供 Chat2Data 的服务框架、数据层、RPC 接口及前端基础。本版本补充和修改了本地部署与源码构建、Excel 解析、模型适配、受限 SQL 生成、结果可视化、邮件和短信验证、自动化验收以及学习文档。发布采用源码快照，完整上游提交历史可在上述 Gitee 仓库查阅。

- `chat2Data/bin/www/js/echarts.min.js` 随附 Apache ECharts 5.4.3，参见 [Apache 2.0 许可](third_party/echarts/LICENSE) 与 [NOTICE](third_party/echarts/NOTICE)。
- 页面引用的 Font Awesome 等外部资源遵循各自的条款。SDK、容器镜像、模型权重、第三方动态库和课程课件未随本仓库分发。
- Qwen、DeepSeek、云片及 SMTP 服务的使用须遵守对应提供方的条款。外部服务产生的费用由使用者承担。
- 练习表和演示截图使用示例订单数据。提交问题或贡献代码时，请移除真实客户信息、密钥和身份凭证。
