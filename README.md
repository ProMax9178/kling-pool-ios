# 可灵号池 iOS

多账号登录、额度查询、自动轮换、每日免费点数。原生 SwiftUI，不走 WebView。

## 功能

- 账号管理：邮箱密码登录或直接贴 cookie，密码存 iOS 钥匙串
- 额度轮换：按剩余点数从高到低选号，提交失败自动冷却 30 分钟换下一个
- 免费点数：一键给所有账号领每日奖励
- 生成：文生 / 图生视频，模型、时长、高质量可选
- 结果：视频一键存相册

## 接口

```
登录      POST https://id.klingai.com/pass/ksi18n/web/login/emailPassword
额度      GET  {base}api/account/point
每日奖励  GET  {base}api/pay/reward?activity=login_bonus_daily
提交任务  POST {base}api/task/submit
查状态    GET  {base}api/task/status?taskId=xxx
取视频    GET  {base}api/works/batch_download_v2?workIds=xxx
```

## 构建

GitHub Actions `macos-26`，产物 `KlingPool-unsigned.ipa`，需自行签名。

- Bundle ID：`com.lxp.klingpool`
- 最低系统：iOS 17.0
