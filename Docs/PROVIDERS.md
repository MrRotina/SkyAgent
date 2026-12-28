# 实时视觉模型与接口

核对日期：2026-12-28。以下能力来自官方文档、模型卡和公开源码。尚未在目标 Mac 上进行真实 API、模型推理或开销验证。

## 云端接口对照

| 接口 | 视觉和会话 | 工具调用和限制 |
| --- | --- | --- |
| **OpenAI GPT-Live-1.2** | `/v1/live/sessions` 通过 WebRTC 接收 H.264 实时视频轨，官方示例支持窗口、屏幕和合成 Canvas。服务端采样并缩放，未公布模型实际读取帧率。 | 可在静音时根据视觉触发委派。后台接不到实时视频轨。Responses 委派每次最多附带 8 张采样帧，client 委派所需图像由应用主动提供。官方价格为共享视频活跃期 0.07 美元/分钟，后台模型和工具另计。 |
| **ModelBest MiniCPM-o 5.5** | WebSocket `mode=omni`，收到 `session.created` 后按 1 Hz 发送 `input.append`。每个单元含一张固定分辨率 JPEG 和一秒 16 kHz 单声道 float32 LE PCM。可使用合成静音，可关闭语音输出。 | 显式开启 `fc_duplex:true` 后支持工具调用、工具结果与外部事件。推荐画面为 640×360 或 640×480。官方已开放 API，尚未核实完整权重公开情况和账户实际费用。 |
| Google Gemini Live Duplex 1 | Live Interactions API，使用 WebRTC 或 WebSocket。连续视觉输入为 1 FPS。 | 支持异步工具调用。官方定位偏英语实时交互，受账户并发限制。作为备选，不进入首轮实现。 |
| OpenAI Realtime 图片路径 | 支持 `input_image` 的 Realtime 型号可以将关键帧作为会话消息输入。 | 保留图片兼容入口。与 `/v1/live/sessions` 的媒体轨接口独立配置和测试。 |

- OpenAI：[GPT-Live-1.2 模型与价格](https://developers.openai.com/api/docs/models/gpt-live-1.2)、[WebRTC 和窗口共享](https://developers.openai.com/api/docs/guides/voice-webrtc)、[视觉触发与委派](https://developers.openai.com/api/docs/guides/live-delegation)、[Realtime 图片输入](https://developers.openai.com/api/docs/guides/realtime-conversations#image-inputs)。
- ModelBest：[MiniCPM-o 5.5 全球协议](https://platform.modelbest.ai/console/docs/api/o5_5)、[中国大陆协议](https://platform.modelbest.cn/console/docs/api/o5_5)。
- Google：[Gemini Live Duplex 1](https://aistudio.google.com/docs/models/gemini-live-duplex-1)、[Live API 能力对照](https://aistudio.google.com/docs/live-api/capabilities)。

## 自托管和源码参考

- **MiniCPM-o 4.5** 提供 9B 权重和 GGUF。官方全双工 Mac 配置为 M4 Max、至少 24 GB 内存，原版 PyTorch 全双工示例要求 NVIDIA GPU 至少 28 GB 显存。M1 Pro 32 GB 的实时吞吐、稳定性和与 16 GB Windows VM 同跑的可行性均待测。本地全双工推理不作为首期前提。参见[官方模型卡](https://huggingface.co/openbmb/MiniCPM-o-4_5)及[量化权重](https://huggingface.co/openbmb/MiniCPM-o-4_5-gguf)。
- **CPM-o Desktop** 提供前台实时感知与后台任务解耦的参考，协议及适配器分离可用于设计 Swift 版接口。参见[架构文档](https://github.com/OpenBMB/CPM-o-Desktop/blob/main/docs/architecture.md)。
- **VideoLLM-online** 参考编码、视觉帧前传和生成异步化。其公开 NVIDIA 吞吐数据不可作为目标 Mac 性能预期。**StreamForest** 参考近期细粒度帧窗和长期事件压缩。**OneStreamer** 的 CUDA 示例以每秒 4 帧采样并保留最多 64 帧，适合研究主动触发。参见 [VideoLLM-online](https://github.com/showlab/videollm-online)、[StreamForest](https://github.com/MCG-NJU/StreamForest)、[OneStreamer 示例](https://github.com/MCG-NJU/OneStreamer/tree/main/Inference)。

## 对照实验

1. **本地基线**。使用合成窗口生成带编号的视觉事件，覆盖 0.2、0.5、1、2 秒，随机化相对于采样周期的相位，每个时长至少 10 次。加入静止区间、细字和相邻连续事件，保留本地单调时钟、事件编号和正确答案。M0 先测采集到预览，具备模型接口后接无副作用的模拟决策和回执。
2. **云端候选**。用户确认供应商、测试输入与费用上限并主动启用后，使用同一合成场景比较 GPT-Live-1.2 与 MiniCPM-o 5.5；以同分辨率的关键帧路径为对照。MiniCPM-o 优先使用合成静音，GPT-Live 先确认所选测试路径接受合成或静音音轨。测试工具只回报事件编号，没有桌面操作、真实麦克风、用户屏幕或账号内容。
3. **度量**。分别记录采集 FPS、发送 FPS、可观测的响应频率，以及画面变化至采集、决策、模拟工具回执的 P50/P95。按事件时长记录漏报、误报及事件顺序。记录断线重连、取消后新帧和回调是否被拦截、CPU、峰值内存、网络字节及账单。目标设备上分别关闭和运行 VM 比较压力，后续可用同一工作负载测量 VM 帧率变化。
4. **解读**。1 Hz 均匀采样的一次视觉事件，单采样等待 P95 约 0.95 秒，尚未包含网络与推理。短于一秒的事件可能完全落在采样间隔内。传输 FPS、模型视觉采样和响应率分开报告，未公开的模型采样频率不从传输统计倒推。
