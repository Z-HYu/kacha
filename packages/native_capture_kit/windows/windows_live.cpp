#include "windows_live.h"
#include <atomic>
#include <audioclient.h>
#include <chrono>
#include <d3d11.h>
#include <deque>
#include <dxgi1_2.h>
#include <ksmedia.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <mmdeviceapi.h>
#include <mutex>
#include <thread>
#include <windows.graphics.capture.interop.h>
#include <windows.graphics.directx.direct3d11.interop.h>
#include <winrt/Windows.Foundation.Metadata.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.Capture.h>
#include <winrt/Windows.Graphics.DirectX.Direct3D11.h>
#include <winrt/Windows.Graphics.DirectX.h>
#include <wrl/client.h>
using Microsoft::WRL::ComPtr;
namespace native_capture_kit {
using namespace winrt::Windows::Graphics;
struct WindowsLive::Impl {
  WindowsLive *owner;
  ComPtr<ID3D11Device> device;
  ComPtr<ID3D11DeviceContext> context;
  ComPtr<ID3D11Texture2D> staging;
  Capture::Direct3D11CaptureFramePool pool{nullptr};
  Capture::GraphicsCaptureSession session{nullptr};
  winrt::event_token token{};
  ComPtr<IMFSinkWriter> writer;
  DWORD video_stream = 0, audio_stream = 0;
  RECT crop{};
  std::string mode;
  std::wstring path;
  int width = 0, height = 0, fps = 30;
  int64_t start_time = -1, last_time = -1;
  std::mutex mutex, error_mutex;
  std::atomic_bool stopping{false};
  std::thread audio_thread;
  std::unique_ptr<ScrollAccumulator> scroll;
  std::unique_ptr<GifStream> gif;
  std::string error;
  bool audio = false;
  int64_t audio_samples = 0;
  explicit Impl(WindowsLive *o) : owner(o) {}
  void Sample(const uint8_t *data, size_t size, DWORD stream, int64_t time,
              int64_t duration) {
    ComPtr<IMFMediaBuffer> buffer;
    Check(MFCreateMemoryBuffer(static_cast<DWORD>(size), &buffer));
    BYTE *bytes;
    Check(buffer->Lock(&bytes, nullptr, nullptr));
    memcpy(bytes, data, size);
    buffer->Unlock();
    buffer->SetCurrentLength(static_cast<DWORD>(size));
    ComPtr<IMFSample> sample;
    Check(MFCreateSample(&sample));
    sample->AddBuffer(buffer.Get());
    sample->SetSampleTime(time);
    sample->SetSampleDuration(duration);
    Check(writer->WriteSample(stream, sample.Get()));
  }
  void Writer() {
    Check(MFStartup(MF_VERSION));
    ComPtr<IMFAttributes> attr;
    Check(MFCreateAttributes(&attr, 2));
    attr->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, TRUE);
    attr->SetUINT32(MF_SINK_WRITER_DISABLE_THROTTLING, TRUE);
    Check(
        MFCreateSinkWriterFromURL(path.c_str(), nullptr, attr.Get(), &writer));
    ComPtr<IMFMediaType> out;
    Check(MFCreateMediaType(&out));
    out->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
    out->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264);
    out->SetUINT32(MF_MT_AVG_BITRATE, 12000000);
    out->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
    MFSetAttributeSize(out.Get(), MF_MT_FRAME_SIZE, width, height);
    MFSetAttributeRatio(out.Get(), MF_MT_FRAME_RATE, fps, 1);
    MFSetAttributeRatio(out.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
    Check(writer->AddStream(out.Get(), &video_stream));
    ComPtr<IMFMediaType> in;
    Check(MFCreateMediaType(&in));
    in->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
    in->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_NV12);
    in->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
    MFSetAttributeSize(in.Get(), MF_MT_FRAME_SIZE, width, height);
    MFSetAttributeRatio(in.Get(), MF_MT_FRAME_RATE, fps, 1);
    MFSetAttributeRatio(in.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
    Check(writer->SetInputMediaType(video_stream, in.Get(), nullptr));
    if (audio) {
      ComPtr<IMFMediaType> aout;
      Check(MFCreateMediaType(&aout));
      aout->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
      aout->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_AAC);
      aout->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, 2);
      aout->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, 48000);
      aout->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
      aout->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 24000);
      Check(writer->AddStream(aout.Get(), &audio_stream));
      ComPtr<IMFMediaType> ain;
      Check(MFCreateMediaType(&ain));
      ain->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
      ain->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
      ain->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, 2);
      ain->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, 48000);
      ain->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
      ain->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, 4);
      ain->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 192000);
      Check(writer->SetInputMediaType(audio_stream, ain.Get(), nullptr));
    }
    Check(writer->BeginWriting());
  }
  void Frame() {
    if (stopping)
      return;
    try {
      std::lock_guard<std::mutex> lock(mutex);
      if (stopping)
        return;
      auto frame = pool.TryGetNextFrame();
      if (!frame)
        return;
      int64_t now = frame.SystemRelativeTime().count();
      if (last_time >= 0 &&
          now - last_time < 10000000 / (mode == "gif" ? 15 : fps))
        return;
      if (start_time < 0)
        start_time = now;
      last_time = now;
      auto access = frame.Surface()
                        .as<::Windows::Graphics::DirectX::Direct3D11::
                                IDirect3DDxgiInterfaceAccess>();
      ComPtr<ID3D11Texture2D> texture;
      Check(access->GetInterface(IID_PPV_ARGS(&texture)));
      D3D11_TEXTURE2D_DESC td{};
      texture->GetDesc(&td);
      if (crop.right > static_cast<LONG>(td.Width) ||
          crop.bottom > static_cast<LONG>(td.Height))
        throw std::runtime_error("显示器尺寸已变化，录制中止。");
      if (!staging) {
        td.Width = width;
        td.Height = height;
        td.Usage = D3D11_USAGE_STAGING;
        td.BindFlags = 0;
        td.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
        td.MiscFlags = 0;
        Check(device->CreateTexture2D(&td, nullptr, &staging));
      }
      D3D11_BOX box{static_cast<UINT>(crop.left),
                    static_cast<UINT>(crop.top),
                    0,
                    static_cast<UINT>(crop.left + width),
                    static_cast<UINT>(crop.top + height),
                    1};
      context->CopySubresourceRegion(staging.Get(), 0, 0, 0, 0, texture.Get(),
                                     0, &box);
      D3D11_MAPPED_SUBRESOURCE map{};
      Check(context->Map(staging.Get(), 0, D3D11_MAP_READ, 0, &map));
      Pixels p;
      p.width = width;
      p.height = height;
      p.bgra.resize(static_cast<size_t>(width) * height * 4);
      for (int y = 0; y < height; ++y)
        memcpy(p.bgra.data() + static_cast<size_t>(y) * width * 4,
               static_cast<uint8_t *>(map.pData) +
                   static_cast<size_t>(y) * map.RowPitch,
               static_cast<size_t>(width) * 4);
      context->Unmap(staging.Get(), 0);
      for (size_t i = 3; i < p.bgra.size(); i += 4)
        p.bgra[i] = 255;
      std::string message = "录制中";
      int total_height = height;
      if (scroll) {
        int delta = scroll->Append(p);
        total_height = scroll->Image().height;
        message = delta < 0 ? "未找到可靠重叠，请回滚一点后缓慢向下滚动"
                            : "请在选区内缓慢向下滚动";
      } else if (gif) {
        gif->Append(p, static_cast<double>(now - start_time) / 10000000.0);
        message = "GIF 录制中 · 最长 60 秒";
      } else {
        std::vector<uint8_t> nv12(static_cast<size_t>(width) * height * 3 / 2);
        auto clamp = [](int v) {
          return static_cast<uint8_t>(std::clamp(v, 0, 255));
        };
        for (int y = 0; y < height; ++y)
          for (int x = 0; x < width; ++x) {
            auto i = (static_cast<size_t>(y) * width + x) * 4;
            int b = p.bgra[i], g = p.bgra[i + 1], r = p.bgra[i + 2];
            nv12[static_cast<size_t>(y) * width + x] =
                clamp(((66 * r + 129 * g + 25 * b + 128) >> 8) + 16);
            if ((x % 2 == 0) && (y % 2 == 0)) {
              int rr = 0, gg = 0, bb = 0;
              for (int yy = 0; yy < 2; ++yy)
                for (int xx = 0; xx < 2; ++xx) {
                  auto j = (static_cast<size_t>(y + yy) * width + x + xx) * 4;
                  bb += p.bgra[j];
                  gg += p.bgra[j + 1];
                  rr += p.bgra[j + 2];
                }
              rr /= 4;
              gg /= 4;
              bb /= 4;
              auto uv = static_cast<size_t>(width) * height +
                        static_cast<size_t>(y / 2) * width + x;
              nv12[uv] =
                  clamp(((-38 * rr - 74 * gg + 112 * bb + 128) >> 8) + 128);
              nv12[uv + 1] =
                  clamp(((112 * rr - 94 * gg - 18 * bb + 128) >> 8) + 128);
            }
          }
        Sample(nv12.data(), nv12.size(), video_stream, now - start_time,
               10000000 / fps);
      }
      if (owner->progress)
        owner->progress(total_height, (now - start_time) / 10000000.0, message);
    } catch (const winrt::hresult_error &e) {
      Fail(winrt::to_string(e.message()));
    } catch (const std::exception &e) {
      Fail(e.what());
    }
  }
  void Fail(const std::string &message) {
    std::lock_guard<std::mutex> guard(error_mutex);
    if (error.empty()) {
      error = message;
      if (owner->failed)
        owner->failed(message);
    }
  }
  struct AudioSource {
    ComPtr<IAudioClient> client;
    ComPtr<IAudioCaptureClient> capture;
    WAVEFORMATEX *format = nullptr;
    struct Chunk {
      int64_t time;
      std::vector<float> samples;
    };
    std::deque<Chunk> chunks;
    ~AudioSource() {
      if (client)
        client->Stop();
      if (format)
        CoTaskMemFree(format);
    }
    void Open(bool loopback) {
      ComPtr<IMMDeviceEnumerator> enumerator;
      Check(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                             IID_PPV_ARGS(&enumerator)));
      ComPtr<IMMDevice> endpoint;
      Check(enumerator->GetDefaultAudioEndpoint(loopback ? eRender : eCapture,
                                                eConsole, &endpoint));
      Check(
          endpoint->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                             reinterpret_cast<void **>(client.GetAddressOf())));
      Check(client->GetMixFormat(&format));
      Check(client->Initialize(AUDCLNT_SHAREMODE_SHARED,
                               loopback ? AUDCLNT_STREAMFLAGS_LOOPBACK : 0,
                               1000000, 0, format, nullptr));
      Check(client->GetService(IID_PPV_ARGS(&capture)));
      Check(client->Start());
    }
    void Read() {
      UINT32 count = 0;
      Check(capture->GetNextPacketSize(&count));
      while (count) {
        BYTE *data;
        UINT32 frames;
        DWORD flags;
        UINT64 position = 0, qpc = 0;
        Check(capture->GetBuffer(&data, &frames, &flags, &position, &qpc));
        Chunk chunk;
        chunk.time = static_cast<int64_t>(qpc);
        bool floating =
            format->wFormatTag == WAVE_FORMAT_IEEE_FLOAT ||
            (format->wFormatTag == WAVE_FORMAT_EXTENSIBLE &&
             reinterpret_cast<WAVEFORMATEXTENSIBLE *>(format)->SubFormat ==
                 KSDATAFORMAT_SUBTYPE_IEEE_FLOAT);
        int output = static_cast<int>(static_cast<int64_t>(frames) * 48000 /
                                      format->nSamplesPerSec);
        for (int n = 0; n < output; ++n) {
          int src = std::min(static_cast<int>(frames) - 1,
                             static_cast<int>(static_cast<int64_t>(n) *
                                              format->nSamplesPerSec / 48000));
          for (int c = 0; c < 2; ++c) {
            float value = 0;
            if (!(flags & AUDCLNT_BUFFERFLAGS_SILENT)) {
              auto *p = data + src * format->nBlockAlign +
                        std::min(c, static_cast<int>(format->nChannels) - 1) *
                            (format->wBitsPerSample / 8);
              if (floating && format->wBitsPerSample == 32)
                memcpy(&value, p, 4);
              else if (floating && format->wBitsPerSample == 64) {
                double s;
                memcpy(&s, p, 8);
                value = static_cast<float>(s);
              } else if (format->wBitsPerSample == 16) {
                int16_t s;
                memcpy(&s, p, 2);
                value = s / 32768.0f;
              } else if (format->wBitsPerSample == 24) {
                int32_t s = p[0] | (p[1] << 8) | (p[2] << 16);
                if (s & 0x800000)
                  s -= 0x1000000;
                value = s / 8388608.0f;
              } else if (format->wBitsPerSample == 32) {
                int32_t s;
                memcpy(&s, p, 4);
                value = s / 2147483648.0f;
              }
            }
            chunk.samples.push_back(value);
          }
        }
        capture->ReleaseBuffer(frames);
        chunks.push_back(std::move(chunk));
        while (chunks.size() > 200)
          chunks.pop_front();
        Check(capture->GetNextPacketSize(&count));
      }
    }
    float At(int64_t time, int channel) {
      while (!chunks.empty()) {
        auto &chunk = chunks.front();
        int64_t n = (time - chunk.time) * 48000 / 10000000;
        if (time < chunk.time)
          return 0;
        if (n * 2 + 1 >= static_cast<int64_t>(chunk.samples.size())) {
          chunks.pop_front();
          continue;
        }
        return chunk.samples[static_cast<size_t>(n) * 2 + channel];
      }
      return 0;
    }
  };
  void AudioLoop(bool system, bool microphone) {
    try {
      winrt::init_apartment(winrt::apartment_type::multi_threaded);
      AudioSource a, b;
      if (system)
        a.Open(true);
      if (microphone)
        b.Open(false);
      LARGE_INTEGER frequency;
      QueryPerformanceFrequency(&frequency);
      while (!stopping) {
        if (system)
          a.Read();
        if (microphone)
          b.Read();
        int64_t video_start;
        {
          std::lock_guard<std::mutex> lock(mutex);
          video_start = start_time;
        }
        if (video_start >= 0) {
          LARGE_INTEGER now;
          QueryPerformanceCounter(&now);
          const int64_t qpc = static_cast<int64_t>(
              now.QuadPart * (10000000.0 / frequency.QuadPart));
          const int64_t target = std::max<int64_t>(
              0, (qpc - video_start - 200000) * 48000 / 10000000);
          while (audio_samples + 480 <= target && !stopping) {
            std::vector<int16_t> mix(960);
            for (int n = 0; n < 480; ++n) {
              const int64_t t =
                  video_start + (audio_samples + n) * 10000000 / 48000;
              for (int c = 0; c < 2; ++c) {
                float v =
                    (system ? a.At(t, c) : 0) + (microphone ? b.At(t, c) : 0);
                mix[n * 2 + c] =
                    static_cast<int16_t>(std::clamp(v, -1.0f, 1.0f) * 32767);
              }
            }
            {
              std::lock_guard<std::mutex> lock(mutex);
              Sample(reinterpret_cast<uint8_t *>(mix.data()),
                     mix.size() * sizeof(int16_t), audio_stream,
                     audio_samples * 10000000 / 48000, 100000);
            }
            audio_samples += 480;
          }
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(5));
      }
    } catch (const winrt::hresult_error &e) {
      Fail(winrt::to_string(e.message()));
    } catch (const std::exception &e) {
      Fail(e.what());
    }
  }
};
WindowsLive::WindowsLive() : impl_(std::make_unique<Impl>(this)) {}
WindowsLive::~WindowsLive() {
  try {
    if (!impl_->stopping)
      Finish(true);
  } catch (...) {
  }
}
void WindowsLive::Start(HMONITOR monitor, const RECT &crop,
                        const std::string &mode, int fps, bool system_audio,
                        bool microphone) {
  auto &i = *impl_;
  if (!Capture::GraphicsCaptureSession::IsSupported())
    throw std::runtime_error("此 Windows 环境不支持图形捕获。");
  if (mode == "mov")
    throw std::runtime_error("Windows 录屏请使用 MP4 格式。");
  i.crop = crop;
  i.width = (crop.right - crop.left);
  i.height = (crop.bottom - crop.top);
  i.fps = mode == "scroll" ? 30 : fps;
  i.mode = mode;
  i.audio = (system_audio || microphone) && mode == "mp4";
  if (mode == "mp4") {
    i.width = i.width / 2 * 2;
    i.height = i.height / 2 * 2;
  }
  if (i.width < 32 || i.height < 32)
    throw std::runtime_error("选区太小。");
  i.path = TempFile(mode == "scroll" ? L"png" : Wide(mode));
  Check(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr,
                          D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0,
                          D3D11_SDK_VERSION, &i.device, nullptr, &i.context));
  ComPtr<IDXGIDevice> dxgi;
  Check(i.device.As(&dxgi));
  winrt::com_ptr<IInspectable> inspectable;
  Check(CreateDirect3D11DeviceFromDXGIDevice(dxgi.Get(), inspectable.put()));
  auto device =
      inspectable
          .as<winrt::Windows::Graphics::DirectX::Direct3D11::IDirect3DDevice>();
  auto factory = winrt::get_activation_factory<Capture::GraphicsCaptureItem,
                                               IGraphicsCaptureItemInterop>();
  Capture::GraphicsCaptureItem item{nullptr};
  Check(factory->CreateForMonitor(
      monitor, winrt::guid_of<Capture::GraphicsCaptureItem>(),
      winrt::put_abi(item)));
  i.pool = Capture::Direct3D11CaptureFramePool::CreateFreeThreaded(
      device,
      winrt::Windows::Graphics::DirectX::DirectXPixelFormat::
          B8G8R8A8UIntNormalized,
      3, item.Size());
  i.session = i.pool.CreateCaptureSession(item);
  if (winrt::Windows::Foundation::Metadata::ApiInformation::IsPropertyPresent(
          L"Windows.Graphics.Capture.GraphicsCaptureSession",
          L"IsCursorCaptureEnabled"))
    i.session.IsCursorCaptureEnabled(mode != "scroll");
  // Keep the OS capture border; hiding it requires a separately granted
  // capability.
  if (mode == "scroll")
    i.scroll = std::make_unique<ScrollAccumulator>();
  else if (mode == "gif") {
    double ratio = std::min(1.0, 640.0 / std::max(i.width, i.height));
    i.gif = std::make_unique<GifStream>(
        i.path, std::max(2, static_cast<int>(i.width * ratio)),
        std::max(2, static_cast<int>(i.height * ratio)));
  } else
    i.Writer();
  std::weak_ptr<WindowsLive> weak = shared_from_this();
  i.token = i.pool.FrameArrived([weak](auto const &, auto const &) {
    if (auto self = weak.lock())
      self->impl_->Frame();
  });
  i.session.StartCapture();
  if (i.audio)
    i.audio_thread = std::thread([&i, system_audio, microphone] {
      i.AudioLoop(system_audio, microphone);
    });
}
std::wstring WindowsLive::Finish(bool cancel) {
  auto &i = *impl_;
  if (i.stopping.exchange(true))
    return L"";
  if (i.pool)
    i.pool.FrameArrived(i.token);
  if (i.session)
    i.session.Close();
  if (i.pool)
    i.pool.Close();
  if (i.audio_thread.joinable())
    i.audio_thread.join();
  std::lock_guard<std::mutex> lock(i.mutex);
  try {
    if (i.writer) {
      Check(i.writer->Finalize());
      i.writer.Reset();
      MFShutdown();
    }
    if (!cancel) {
      if (i.gif)
        i.gif->Finish();
      if (i.scroll)
        SavePng(i.scroll->Image(), i.path);
      if (i.start_time < 0)
        throw std::runtime_error("未收到有效帧。");
    } else
      DeleteFileW(i.path.c_str());
    return cancel ? L"" : i.path;
  } catch (...) {
    DeleteFileW(i.path.c_str());
    throw;
  }
}
} // namespace native_capture_kit
