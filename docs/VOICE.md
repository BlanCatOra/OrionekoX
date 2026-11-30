# 语音对话

在聊天底部点「＋ → 语音对话」。页面显示转写来源和所用会话。点「开始录音」后授权麦克风，直接说话。检测到语音后连续安静约一秒会自动结束录音，也可以点「结束录音并发送」。单次录音最长一分钟。

转写文字作为一条普通用户消息发送给该会话当前的 Agent 和模型。配置了合成服务时，应用将完成的回复按标点分句，依次合成和播放。返回聊天可查看本轮文字。编辑框里尚未发送的草稿和附件可以继续编辑。

收到待确认的工具调用时，语音页显示工具和操作详情。点「允许一次」或「拒绝」后，Agent 继续本轮对话。多项操作依次确认，完整回复在本轮结束后朗读。点「停止语音」可结束等待中的当前操作。

点「打断并说话」会终止本轮仍在执行的语音操作并重新打开麦克风。点「停止语音」、离开语音页或将应用切到后台都会停止本轮。在 Android 上，来电响铃或系统切到通话模式时，本轮录音、转写和朗读会停止。播放时收到音频焦点转移或耳机断开通知，也会结束本轮。恢复后点「重新说话」开始下一轮。每轮录音和朗读交替进行。

在语音页打开「连续对话」。朗读结束后会在同一会话开始下一次录音。关掉开关、点「停止语音」、收起页面或切到其他应用时，连续对话随之结束。重新打开语音页时默认使用单轮模式。

## 从 Android 系统唤起

打开「设置 → 系统 → Android 助手」，选择一个 Agent 和会话，再点「设为默认助手」。在 Android 的选择页确认 OrionekoX。用手机系统分配给默认助手的手势或按键打开面板，点「说话」进入语音对话，或点「打字」打开会话输入框。从其他应用进入语音页时，点「收起助手」返回原应用，点「继续聊天」留在 OrionekoX 查看本轮消息。

系统设置的「强行停止」可能重置默认助手。再次打开 OrionekoX，进入「设置 → 系统 → Android 助手」核对并重新选择。

也可以在同一页面添加 OrionekoX 快捷设置磁贴。磁贴可与手机原有的默认助手同时使用。系统快捷方式可打开 `orionekox://assistant/open` 进入绑定会话。使用 `orionekox://assistant/open?mode=voice` 时，语音页等待用户点「开始录音」。实体按键、手势和锁屏时的入口由设备系统配置决定。

在支持 Android 文字选择扩展的应用里，选中文字后点「问 OrionekoX」。预览文字并选择会话，确认后将选区加入该会话草稿。回到原应用时，所选正文保留原样。

在支持屏幕访问的 Android 助手面板点「问当前屏幕」。预览这次截图，核对目标会话，再点「加入草稿」或「追加到草稿」。回到聊天后可以补充问题，再发送给支持图片的模型。取消预览会清除此次截图。也可以从 Android 截图工具通过系统分享送入聊天草稿。[Android 助手屏幕访问](https://developer.android.com/reference/android/service/voice/VoiceInteractionSession#onHandleScreenshot(android.graphics.Bitmap))

会话已选定的模型明确不支持图片时，预览会提示「当前模型不支持图片」。点目标会话可以换到标有「支持图片」的会话。也可以先加入当前草稿，在聊天中换模型后再发送。

## Android 本机转写

在[包含本机转写组件的 Android 调试包](debug-build.md#本机转写调试包)里，打开「语音档案」，启用「本机转写」。下载并解压 SenseVoiceSmall 2024-07-17 INT8，通过系统文件窗口选择包含 `model.int8.onnx` 与 `tokens.txt` 的目录，再保存档案。模型由 FunAudioLLM 提供，使用 sherpa-onnx 的转换版本。[模型说明与下载](https://k2-fsa.github.io/sherpa/onnx/sense-voice/pretrained.html) · [模型授权](https://github.com/modelscope/FunASR/blob/main/MODEL_LICENSE)

手机在录音结束后生成转写文字。录音留在手机，会话按所选模型或 Harness 接收转写。可沿用档案里的合成服务朗读回复，也可以只使用本机转写并阅读会话正文。模型在设备上安装一次，每个 Agent 分别选择转写方式。

## 语音服务

在「模型与服务商」添加支持音频接口的 OpenAI 兼容服务商。打开语音页下方的「语音档案」，选择语音服务商，填写该服务提供的转写模型、合成模型和音色后保存。Android 助手设置可打开绑定 Agent 的同一档案。档案按 Agent 保存，应用内语音、系统面板和磁贴沿用这份配置。聊天继续使用会话已有的模型或 Harness 配置。

语音服务接收两种请求。

| 接口 | 请求和响应 |
| --- | --- |
| `POST /audio/transcriptions` | multipart 表单内的 `file` 为 16 kHz 单声道 PCM16 WAV，并带有 `model` 和 `response_format=json`。服务返回 `text`。 |
| `POST /audio/speech` | JSON 指定 `model`、`voice`、`input`、`response_format=wav`。接受单声道或双声道 16 位 PCM WAV。 |

语音页沿用所选服务商配置的基础地址和鉴权。应用把录音发送给该语音服务，把识别文字发送给聊天后端，并把需要朗读的回复发送给语音服务。应用在本轮结束后释放录音缓冲，会话历史保存本轮文字。

默认参数为 `whisper-1`、`gpt-4o-mini-tts` 和 `alloy`。服务商自身的模型供给、语言和响应时间决定可用效果。接口和音色说明见 [OpenAI 语音转文字](https://developers.openai.com/api/docs/guides/speech-to-text) 和 [OpenAI 文字转语音](https://developers.openai.com/api/docs/guides/text-to-speech)。

Android 通过系统录音和播放设备处理 PCM。语音页显示系统回声消除在当前录音中是否启用。Linux 使用 PulseAudio 或 PipeWire 的 PulseAudio 兼容服务，需有 `parec` 和 `paplay`。

## 搜索录音

在「文件工作区」或 Agent 的「专属文件」导入 MP3、M4A、AAC、WAV、FLAC、OGG 或 Opus 音频。可直接播放，拖动进度条定位。

点「转写录音」建立索引。已安装的 Android 本机 SenseVoice 可在离线时转写。选用语音档案中的服务时，确认服务器地址后发送检测到讲话的片段。本机转写可使用模型返回的时间，语音服务的结果按发送片段的起点定位。

点「停止转写」可保留当前已完成的片段。重开原件，选择「继续转写」沿用同一引擎。在「全局搜索 → 便签与文件」输入词语，打开正文命中后从相应位置播放。音频原件和转写索引按工作区显示，导出可取回原格式。

Android 使用系统媒体组件。Linux 需有 FFmpeg 的 `ffmpeg`、`ffprobe` 和 PulseAudio 兼容的 `pacat`。
