# 语音对话

在聊天右上角打开「更多操作 → 语音对话」。页面显示转写来源和所用会话。点「开始录音」后说话。检测到语音后连续安静约一秒会自动结束录音，也可以点「结束录音并发送」。单次录音最长一分钟。

转写文字作为一条普通用户消息发送给该会话当前的 Agent 和模型。配置了合成服务时，应用将完成的回复按标点分句，依次合成和播放。返回聊天可查看本轮文字。编辑框里尚未发送的草稿和附件可以继续编辑。

收到待确认的工具调用时，语音页显示工具和操作详情。点「允许一次」或「拒绝」后，Agent 继续本轮对话。多项操作依次确认，完整回复在本轮结束后朗读。点「停止语音」可结束等待中的当前操作。

点「打断并说话」会终止本轮仍在执行的语音操作并重新打开麦克风。点「停止语音」、离开语音页或将应用切到后台都会停止本轮。在 Android 上，来电响铃或系统切到通话模式时，本轮录音、转写和朗读会停止。播放时收到音频焦点转移或耳机断开通知，也会结束本轮。恢复后点「重新说话」开始下一轮。每轮录音和朗读交替进行。

在语音页打开「连续对话」。朗读结束后会在同一会话开始下一次录音。关掉开关、点「停止语音」、收起页面或切到其他应用时，连续对话随之结束。重新打开语音页时默认使用单轮模式。

## 从 Android 系统唤起

打开「设置 → 系统 → Android 助手」，选择一个 Agent 和会话，再点「设为默认助手」。在 Android 的选择页确认 OrionekoX。用手机系统分配给默认助手的手势或按键打开面板，点「说话」进入语音对话，或点「打字」打开会话输入框。从其他应用进入语音页时，点「收起助手」返回原应用，点「继续聊天」留在 OrionekoX 查看本轮消息。

可以打开「唤起时开始录音」。在 Android 12 及以上用系统默认助手入口唤起时，助手面板随即显示录音状态。快捷设置磁贴、音量快捷键和呼名唤醒入口也沿用此设置。录音时可点结束发送，收起面板会结束本次录音。

系统设置的「强行停止」可能重置默认助手。再次打开 OrionekoX，进入「设置 → 系统 → Android 助手」核对并重新选择。

也可以在同一页面添加 OrionekoX 快捷设置磁贴。磁贴可与手机原有的默认助手同时使用。系统快捷方式可打开 `orionekox://assistant/open` 进入绑定会话。使用 `orionekox://assistant/open?mode=voice` 时，语音页等待用户点「开始录音」。实体按键、手势和锁屏时的入口由设备系统配置决定。

在支持 Android 文字选择扩展的应用里，选中文字后点「问 OrionekoX」。预览文字并选择会话，确认后将选区加入该会话草稿。回到原应用时，所选正文保留原样。

在支持屏幕访问的 Android 助手面板点「问当前屏幕」。预览这次截图，核对目标会话，再点「加入草稿」或「追加到草稿」。回到聊天后可以补充问题，再发送给支持图片的模型。取消预览会清除此次截图。也可以从 Android 截图工具通过系统分享送入聊天草稿。[Android 助手屏幕访问](https://developer.android.com/reference/android/service/voice/VoiceInteractionSession#onHandleScreenshot(android.graphics.Bitmap))

会话已选定的模型明确不支持图片时，预览会提示「当前模型不支持图片」。点目标会话可以换到标有「支持图片」的会话。也可以先加入当前草稿，在聊天中换模型后再发送。

## 预设系统操作审批

打开「设置 → 系统 → Android 助手」，绑定使用 API 的 Agent 后点「系统操作审批」。也可以从该 Agent 的「本机工具」打开同一份规则。音量、亮度、手电筒、打开应用和系统导航等操作可分别选「自动执行」「每次询问」或「禁止」。选择后立即保存，系统助手、应用内语音和聊天共用这份规则。

例如，把「媒体音量」设为「自动执行」，下次可说「把音量调到四成」。按名称启动应用使用「打开应用」的审批规则。首次设置屏幕亮度，可在 Android 助手页点「屏幕亮度」打开系统授权。 [Android 修改系统设置](https://developer.android.com/reference/android/provider/Settings.System#canWrite(android.content.Context))

## Android 本机转写

在[包含本机转写组件的 Android 调试包](debug-build.md#本机转写调试包)里，打开「语音档案」，启用「本机转写」。下载并解压 SenseVoiceSmall 2024-07-17 INT8，通过系统文件窗口选择包含 `model.int8.onnx` 与 `tokens.txt` 的目录，再保存档案。模型由 FunAudioLLM 提供，使用 sherpa-onnx 的转换版本。[模型说明与下载](https://k2-fsa.github.io/sherpa/onnx/sense-voice/pretrained.html) · [模型授权](https://github.com/modelscope/FunASR/blob/main/MODEL_LICENSE)

手机在录音结束后生成转写文字。录音留在手机，会话按所选模型或 Harness 接收转写。可沿用档案里的合成服务朗读回复，也可以只使用本机转写并阅读会话正文。模型在设备上安装一次，每个 Agent 分别选择转写方式。

## 语音服务

在「模型与服务商」添加提供语音能力的服务。语音页的「语音档案」可选择已有 Provider 和语音协议。对兼容服务点「拉取语音模型」，从目录中选择转写或合成模型，也可以手动填写模型 ID。DeepSeek App 协议使用 Provider 的 ASR 和 TTS 接口。选好音色后可以试听。档案按 Agent 保存，应用内语音、Android 助手和磁贴共用。聊天继续使用会话里的模型或 Harness。

OpenAI 兼容协议接收两种请求。

| 接口 | 请求和响应 |
| --- | --- |
| `POST /audio/transcriptions` | multipart 表单内的 `file` 为 16 kHz 单声道 PCM16 WAV，并带有 `model` 和 `response_format=json`。服务返回 `text`。 |
| `POST /audio/speech` | JSON 指定 `model`、`voice`、`input`、`response_format=wav`。接受单声道或双声道 16 位 PCM WAV。 |

语音页沿用所选服务商配置的基础地址和鉴权。应用把录音发送给该语音服务，把识别文字发送给聊天后端，并把需要朗读的回复发送给语音服务。应用在本轮结束后释放录音缓冲，会话历史保存本轮文字。

接口和音色见 [OpenAI 语音转文字](https://developers.openai.com/api/docs/guides/speech-to-text)、[OpenAI 文字转语音](https://developers.openai.com/api/docs/guides/text-to-speech) 和 [DeepSeek App 能力](https://api-docs.deepseek.com/zh-cn/guides/build_a_chatbot/)。

Android 语音页显示当前录音的系统回声消除状态。Linux 使用 PulseAudio 或 PipeWire 的 PulseAudio 兼容服务，需有 `parec` 和 `paplay`。Windows 使用系统默认通信设备。可在「设置 → 隐私和安全性 → 麦克风」允许桌面应用访问麦克风。 [Windows 麦克风设置](https://support.microsoft.com/en-us/windows/privacy/turn-on-app-permissions-for-your-microphone-in-windows)

## 搜索录音

在「文件工作区」或 Agent 的「专属文件」导入 MP3、M4A、AAC、WAV、FLAC、OGG 或 Opus 音频。可直接播放，拖动进度条定位。

点「转写录音」建立索引。已安装的 Android 本机 SenseVoice 可在离线时转写。选用语音档案中的服务时，确认服务器地址后发送检测到讲话的片段。本机转写可使用模型返回的时间，语音服务的结果按发送片段的起点定位。

点「停止转写」可保留当前已完成的片段。重开原件，选择「继续转写」沿用同一引擎。在「全局搜索 → 便签与文件」输入词语，打开正文命中后从相应位置播放。音频原件和转写索引按工作区显示，导出可取回原格式。

Android 使用系统媒体组件。桌面端使用 `ffmpeg` 和 `ffprobe` 读取录音与制作索引。Windows 通过系统媒体组件播放，Linux 通过 PulseAudio 兼容的 `pacat` 播放。 [FFmpeg 下载](https://ffmpeg.org/download.html)

## 搜索视频

在工作区导入 MP4、M4V、MOV、MKV 或 WebM，播放器在当前页面显示画面。可拖动时间条、暂停和继续。点「转写音轨」可以索引讲话内容，沿用录音的转写设置和继续方式。

应用会读取可识别的内嵌文字字幕，保存字幕轨和起止时间。「全局搜索 → 便签与文件」的字幕与转写结果带有各自的时间。点任一条即可从该处播放。暂停保留当前画面。重新转写音轨时会保留已读取的字幕。

在视频预览点「识别画面」。应用分段抽取画面，优先读取变化处，按时间保存识别出的文字。暂停后可接着识别。安装本机图片检索模型后，可以按描述或参考图查找视频画面。已经读过画面文字的视频，可点「补充画面内容」加入语义索引。搜索结果显示「画面文字」「画面内容」或「相似画面」，点开可从命中时间播放。抽取图片在本轮识别期间读取，工作区保存可重建的文字和向量索引。

Android 使用系统视频解码器，可读取 MP4 与 MOV 中的 `tx3g` 字幕。桌面端用 FFmpeg 读取视频信息、文字字幕和音轨。Windows 通过 Media Foundation 播放，Linux 通过系统 libmpv 播放。
