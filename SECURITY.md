# 安全说明

## 支持范围

目前仅维护最新的 `main` 分支。安全问题修复后会直接在 `main` 中发布。

## 报告漏洞

请不要在公开 Issue 中披露安全问题。请通过以下方式私下报告：

1. 使用 GitHub 仓库的 **Security → Report a vulnerability**（Security Advisories），或
2. 发送邮件至 `cayww9@gmail.com`，标题注明 “NihonList Security”

报告时请尽量包含：受影响的版本/提交、复现步骤或概念验证、可能的影响以及缓解建议。维护者会在收到后尽快确认，并在修复发布后致谢（如你愿意）。

## 范围

本应用是本地优先的 iOS 应用：学习记录保存在设备本地，仅在按需下载真人发音时访问 Gitee 音频仓库。重点关注：

- 备份文件导入（`BackupDocument` / `importBackup`）对异常 JSON 的处理
- 音频下载与缓存路径处理（`AudioCache`）
- 在线词典模板链接的 URL 构造
- CI 配置中的凭据泄露风险

请注意：词库与音频数据使用 CC BY-NC 4.0 许可，未经授权的商业分发属于许可问题，不属于安全漏洞，请通过 Issue 或邮件沟通。

## 凭据与隐私

- 请勿在 Issue、日志或提交中粘贴 Apple 签名凭据、Gitee 令牌、设备 UDID 等敏感信息。
- `.gitignore` 已忽略签名相关文件与构建产物；贡献前请再次检查暂存区。
