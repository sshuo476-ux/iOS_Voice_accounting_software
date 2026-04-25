# iOS Voice Accounting Software

一款面向日常消费场景的 AI 语音记账 App。用户可以通过语音说出消费内容，例如“午餐 42 元 餐饮”，应用会录制音频、上传到后端、调用 AI 模型解析金额 / 标题 / 分类，并在客户端生成可编辑的账目草稿，确认后统一保存。

## 功能特点

- 语音记账：点击开始录音，再次点击结束录音。
- 音频上传：录音以 `.m4a` 格式上传到后端。
- AI 解析：后端调用 DashScope 兼容 OpenAI API 的多模态模型解析音频内容。
- 分类匹配：客户端会把当前分类数据传给后端，AI 只能从已有分类中选择。
- 结果确认：AI 返回的账目会以草稿形式展示，用户可以编辑金额、标题、分类和时间。
- 统一保存：支持一次性保存多条语音识别出的账目。
- 数据视图：包含记账、统计、历史、设置等基础页面。

## 技术栈

- iOS / macOS 客户端：SwiftUI
- 录音：AVFoundation
- 网络请求：URLSession
- 后端：Python Flask
- 文件存储：Supabase Storage
- AI 解析：DashScope `qwen-omni-turbo-0119`

## 项目结构

当前 GitHub 仓库主要包含 iOS 客户端代码：

```text
VoiceAccountClient/
├── voice-account/
│   ├── ContentView.swift
│   ├── voice_accountApp.swift
│   ├── Item.swift
│   ├── voice-account.entitlements
│   └── Assets.xcassets/
├── voice-account.xcodeproj/
├── voice-accountTests/
└── voice-accountUITests/
```

后端服务位于本地工作区的 `VoiceAccountServer/`，用于接收音频、上传 Supabase 并调用 AI 解析。

## 后端接口

### 上传音频

```http
POST /upload-audio
Content-Type: multipart/form-data
```

表单字段：

```text
file: .m4a 音频文件
```

返回示例：

```json
{
  "url": "https://xxx.supabase.co/storage/v1/object/public/user-audio/recordings/audio.m4a",
  "path": "recordings/audio.m4a"
}
```

### AI 解析音频

```http
POST /audio/parse
Content-Type: application/json
```

请求示例：

```json
{
  "audio_url": "https://example.com/audio.m4a",
  "categories": [
    {"id": "food", "name": "餐饮"},
    {"id": "transport", "name": "交通"}
  ]
}
```

返回示例：

```json
{
  "items": [
    {
      "amount": 42,
      "title": "午餐",
      "category_id": "food"
    }
  ]
}
```

## 本地运行

### 1. 启动后端服务

进入后端目录：

```bash
cd /Users/mac/Desktop/VoiceAccount/VoiceAccountServer
```

安装依赖：

```bash
source .venv/bin/activate
pip install -r requirements.txt
```

创建或更新 `.env`：

```env
SUPABASE_URL=你的 Supabase URL
SUPABASE_SERVICE_ROLE_KEY=你的 Supabase Service Role Key
DASHSCOPE_API_KEY=你的 DashScope API Key
```

启动服务：

```bash
flask --app app run --host 127.0.0.1 --port 5000
```

浏览器访问下面地址，如果返回 JSON，说明接口已启动：

```text
http://127.0.0.1:5000/audio/upload
```

### 2. 运行 iOS / macOS 客户端

打开 Xcode 项目：

```bash
open /Users/mac/Desktop/VoiceAccount/VoiceAccountClient/voice-account.xcodeproj
```

在 Xcode 中选择：

```text
Scheme: voice-account
Destination: My Mac 或 iPhone Simulator
```

然后点击运行按钮。

## 使用流程

1. 打开 App，进入“记账”页面。
2. 点击“语音输入”卡片开始录音。
3. 再次点击结束录音。
4. App 会上传 `.m4a` 音频并显示 AI 解析动画。
5. AI 返回账目草稿后，可以编辑金额、标题、分类、时间。
6. 点击“统一保存”，账目会进入今日记录。

## 注意事项

- `.env` 中包含敏感密钥，不要提交到 GitHub。
- 当前客户端默认请求地址是 `http://127.0.0.1:5000`。
- 如果使用 iPhone 真机运行，`127.0.0.1` 指的是手机本机，需要改成电脑的局域网 IP。
- 如果 Supabase bucket 是私有的，AI 可能无法通过公开 URL 读取音频，需要改用 signed URL。
- macOS 运行时需要允许麦克风权限，项目已配置 audio input entitlement。

## 后续计划

- 将后端代码整理进同一个仓库。
- 接入真实账本持久化存储。
- 增加登录和用户隔离。
- 支持更多自然语言记账表达。
- 优化 AI 解析失败时的重试和手动修正流程。
