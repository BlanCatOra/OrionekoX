# 语音对话

在聊天底部点「＋ → 语音对话」。页面显示接收录音的语音服务商和所用会话。点「开始录音」后授权麦克风，直接说话。检测到语音后连续安静约一秒会自动结束录音，也可以点「结束录音并发送」。单次录音最长一分钟。

转写文字作为一条普通用户消息发送给该会话当前的 Agent 和模型。聊天回复完成后，应用按标点分句，依次合成和播放。返回聊天可查看本轮文字。编辑框里尚未发送的草稿和附件可以继续编辑。

点「打断并说话」会终止本轮仍在执行的语音操作并重新打开麦克风。点「停止语音」、离开语音页或将应用切到后台都会停止本轮。音频焦点被别的应用占用后，Android 会结束录音或播放。返回页面后可手动开始下一轮。每轮录音和朗读交替进行。

## 语音服务

在「模型与服务商」添加支持音频接口的 OpenAI 兼容服务商。语音页默认使用当前聊天服务商中可用的一项，也可单独选择语音服务商。点语音页下方的服务商名称，填写该服务实际提供的转写模型、合成模型和音色。聊天仍使用会话已有的模型或 Harness 配置。

语音服务接收两种请求。

| 接口 | 请求和响应 |
| --- | --- |
| `POST /audio/transcriptions` | multipart 表单内的 `file` 为 16 kHz 单声道 PCM16 WAV，并带有 `model` 和 `response_format=json`。服务返回 `text`。 |
| `POST /audio/speech` | JSON 指定 `model`、`voice`、`input`、`response_format=wav`。接受单声道或双声道 16 位 PCM WAV。 |

语音页沿用所选服务商配置的基础地址和鉴权。应用把录音发送给该语音服务，把识别文字发送给聊天后端，并把需要朗读的回复发送给语音服务。应用在本轮结束后释放录音缓冲，会话历史保存本轮文字。

默认参数为 `whisper-1`、`gpt-4o-mini-tts` 和 `alloy`。服务商自身的模型供给、语言和响应时间决定可用效果。接口和音色说明见 [OpenAI 语音转文字](https://developers.openai.com/api/docs/guides/speech-to-text) 和 [OpenAI 文字转语音](https://developers.openai.com/api/docs/guides/text-to-speech)。

Android 通过系统录音和播放设备处理 PCM。语音页显示系统回声消除在当前录音中是否启用。Linux 使用 PulseAudio 或 PipeWire 的 PulseAudio 兼容服务，需有 `parec` 和 `paplay`。
