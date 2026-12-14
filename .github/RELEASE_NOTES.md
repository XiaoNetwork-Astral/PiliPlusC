## 更新内容

**升级后，请在「认知滤网」中重新确认并开启 AI 屏蔽。** 原有配置会保留。校准向导的「后台自动整理」默认关闭，需要单独开启。

- 开启 AI 屏蔽前可查看判定服务、模型和本机每日估算上限。更换接口地址、密钥或模型后，对应的自动调用会暂停，需重新确认。
- 阿里百炼预览版已下线。要继续使用，请在「AI 提供商」中重新选择阿里百炼并确认正式版费用。应用不会自动切换到付费模型。
- 百炼判定的本机估算上限默认为每天 0.10 元。并发判定会预留用量，服务商未返回有效用量时采用估算值。收到余额不足或额度耗尽提示后，对应的自动调用会暂停。本机估算不能保证零扣费，实际费用以服务商账单为准。手动测试连接可能产生费用，不计入本机用量。
- 新增「播放设置 → 退出详情页自动小窗」，默认关闭。播放视频时返回列表可继续观看，拖动小窗可调整位置，点击画面可恢复详情。全屏时先退出全屏，暂停或播完后返回不会打开小窗。「后台画中画」仍可单独设置。

## Updates

**After upgrading, review and re-enable AI filtering in Cognitive Filter.** Your existing configuration is retained. Background organization in the calibration wizard is off by default and requires separate consent.

- Review the service, model and estimated daily limit before enabling AI filtering. Changing an endpoint, API key or model pauses automatic requests for that service until you confirm again.
- The Alibaba Cloud Model Studio preview model has retired. To continue using Model Studio, select it again in the AI provider settings and confirm pricing for the production model. The app will not switch you to a paid model automatically.
- The default local estimate limit for Model Studio filtering is CNY 0.10 per day. Concurrent requests reserve their estimated usage in advance. Missing or invalid usage data falls back to an estimate. Automatic requests pause when the provider reports insufficient funds or exhausted quota. Local estimates cannot guarantee zero charges. Your provider determines the actual bill. Manual connection tests may incur charges outside the local estimate.
- Enable the new in-app mini player in playback settings to keep watching when you return to the list. Drag to move it or tap the video to reopen the details page. Back exits fullscreen first. Paused or finished videos stay closed. This option is off by default and works independently of background picture-in-picture.
