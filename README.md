# ClosetMind v2 — Tủ Đồ Thông Minh, Phối Đồ AI & Phòng Thay Đồ Chung

**ClosetMind v2** là nền tảng quản lý tủ đồ & trợ lý phối đồ cá nhân đa nền tảng gồm:
- **App Flutter Android (`apps/closetmind_app`):** 5 tab chuẩn Editorial Lookbook — **Tủ đồ** (tách nền on-device bằng Google ML Kit Subject Segmentation + tạo dấu vân tay thời trang nền), **Lịch tuần & Vali du lịch AI** (Phối nhanh 1 bước qua Lõi AI, chọn dịp & ghi chú riêng từng ngày, xếp vali AI 5 chiều đồng bộ hai chiều thời gian thực với Web, mở nhanh Phòng chung kèm mã QR), **Thử đồ AI** (Before/After + Try-On nguyên bộ + consent theo từng ảnh), **Phòng chung** (Phòng thay đồ chung Realtime 2 lớp qua mã 6 ký tự / QR), và **Thống kê** (tỷ lệ khai thác 30 ngày, món bị lãng quên, phân bổ màu sắc & nhóm đồ).
- **Web App & Landing 3D (`apps/closetmind_web`):** React + Vite + TypeScript + Motion + Three.js (`Atelier Trunk` Vali 3D & Landing tương tác), đồng bộ tài khoản Firebase Auth / Firestore / Cloudinary với App Android và kèm bảng điều hành `/admin` giám sát provider AI.
- **Backend `.NET 10` AI Gateway (`src/ClosetMind.Api`):** Xác thực **Firebase ID Token** (RS256), **Per-user Rate Limiting**, Pipeline phối đồ 2-pass (**Lõi AI Python** + **Gemini** / **Groq** xoay vòng nhiều khóa), **FashionPlaybook.json** (tri thức thời trang + 6 `stylePreset`), **Open-Meteo** thời tiết có cache, chuỗi `ITryOnProvider` có cache SHA-256 (**Modal Serverless GPU** → **fal.ai** → **Hugging Face Space**), và ký **Cloudinary Signed Upload / Delete**.
- **Lõi AI Thời trang (`ml/fashion_core`, `modal/fashion_core_modal.py`):** Dịch vụ Python FastAPI không lưu trạng thái chạy **Marqo-FashionSigLIP** (75% ảnh + 25% nhãn tiếng Anh, lượng tử hóa int8) + **OutfitTransformer ONNX** (CP/CIR) + hệ 22 `lifeTags` để chấm điểm phối đồ trước khi LLM giải thích, giúp giảm tải token và giữ ổn định đầu ra.
- **Firebase Spark Free (`firestore.rules`, `firebase.json`):** Firebase Auth (Google Sign-In & Email/Password), Cloud Firestore Realtime và Firebase Hosting (`https://closetmind-9980c.web.app`).
- **Modal Serverless GPU (`modal/fashn_vton_modal.py`):** Self-host **FASHN VTON 1.5** trên GPU L4 với `scaledown_window=90`.

---

## Cấu trúc thư mục chính

```text
ClosetMind/
├── apps/closetmind_app/        # App Flutter Android (Material 3 Editorial Lookbook)
├── apps/closetmind_web/        # Web App + Landing 3D + /admin (React/Vite/TS/Three.js)
├── src/ClosetMind.Api/         # Web API .NET 10 (Controllers / Services / Models)
├── tests/ClosetMind.ApiChecks/ # Bộ kiểm thử tích hợp HTTP mock (219 checks)
├── ml/fashion_core/            # Lõi AI Thời trang (SigLIP + OutfitTransformer ONNX)
├── modal/fashn_vton_modal.py   # Endpoint GPU FASHN VTON 1.5 trên Modal
├── modal/fashion_core_modal.py # Endpoint Lõi AI Thời trang trên Modal
├── firestore.rules             # Luật bảo mật Firestore (Tủ đồ, Vali & Phòng chung)
├── firebase.json / .firebaserc # Cấu hình deploy Firestore Rules & Firebase Hosting
└── Dockerfile                  # Multi-stage container .NET 10 (Render / Cloud Run)
```

---

## Các endpoint Backend `.NET 10`

| Method | Path | Auth | Rate Limit | Mục đích |
| --- | --- | --- | --- | --- |
| `GET` | `/health` | Không | Không | Liveness / startup probe |
| `POST` | `/api/garment-recognition` | Bearer Firebase JWT | `ai-standard` (12/phút/user) | Nhận diện ảnh món đồ (`enLabel` + `lifeTags`, Gemini → Groq) |
| `POST` | `/api/garments/embed` | Bearer Firebase JWT | `ai-standard` (12/phút/user) | Tạo dấu vân tay vector int8 SigLIP cho món đồ |
| `POST` | `/api/outfit-suggestions` | Bearer Firebase JWT | `ai-standard` (12/phút/user) | Gợi ý 1–3 bộ phối đồ 1 bước qua Lõi AI + `styleMemory` |
| `POST` | `/api/weekly-outfits` | Bearer Firebase JWT | `ai-standard` (12/phút/user) | Lập lịch phối đồ 3–7 ngày theo thời tiết Open-Meteo |
| `POST` | `/api/weekly-outfits/swap-day` | Bearer Firebase JWT | `ai-standard` (12/phút/user) | Đổi riêng 1 ngày trong lịch mà không lặp món liền kề |
| `POST` | `/api/stylist-agent/travel-pack` | Bearer Firebase JWT | `ai-standard` (12/phút/user) | AI Agent xếp Vali du lịch 5 chiều (điểm đến, thời tiết & đồ capsule) |
| `POST` | `/api/stylist-agent/travel-pack/swap-day` | Bearer Firebase JWT | `ai-standard` (12/phút/user) | Đổi riêng 1 ngày trong Vali du lịch giữ ưu tiên đồ đã xếp |
| `POST` | `/api/try-on` | Bearer Firebase JWT | `ai-tryon` (2/phút/user) | Thử đồ ảo 2D (`PersonImage`, `GarmentImage`, `Category`, `GarmentPhotoType`) |
| `POST` | `/api/try-on/outfit` | Bearer Firebase JWT | `ai-tryon` (2/phút/user) | Thử đồ ảo nguyên bộ (áo + quần/váy chuỗi + giày tùy chọn) |
| `POST` | `/api/media/upload-signature` | Bearer Firebase JWT | `ai-standard` (30/phút/user) | Cấp chữ ký Signed Upload Cloudinary (`garments` hoặc `tryon-results`) |
| `DELETE` | `/api/media` | Bearer Firebase JWT | `ai-standard` (30/phút/user) | Xóa ảnh Cloudinary (kiểm tra anti-IDOR đúng prefix `closetmind/{uid}/`) |
| `GET` | `/api/admin/overview` | Bearer Admin JWT | `ai-standard` (30/phút/user) | Telemetry vận hành provider AI & cache cho trang `/admin` |

---

## Cấu hình biến môi trường & User Secrets

Không đặt khóa bí mật trong `appsettings.json`, `launchSettings.json`, `Dockerfile` hoặc Git.
- **Local Development:** Lưu qua `dotnet user-secrets` (`UserSecretsId: closetmind-ai-api-local`) hoặc biến môi trường.
- **Production (Cloud Run):** Truyền qua Cloud Run Environment Variables / Secret Manager. Ở `Production`, API **fail-fast lúc khởi động** nếu `Auth:Enabled=false`, thiếu `Auth:FirebaseProjectId`, hoặc thiếu `ConfirmationToken:Secret` (≥ 32 bytes).

| Biến môi trường (`__`) / User Secret (`:`) | Bắt buộc (Prod) | Mặc định | Ghi chú |
| --- | --- | --- | --- |
| `Auth:Enabled` | Có (`true`) | `true` | Chỉ cho phép `false` khi test cục bộ ở `Development` |
| `Auth:FirebaseProjectId` | Có | `""` | Firebase Project ID để xác thực `iss` & `aud` của JWT |
| `ConfirmationToken:Secret` | Có | `""` | Chuỗi bí mật ≥ 32 ký tự cho HMAC-SHA256 |
| `Cors:AllowedOrigins:0` | Tùy chọn | `[]` | Danh sách origin được phép (nếu gọi từ web) |
| `RateLimit:StandardPerMinute` | Không | `12` | Giới hạn/phút/user cho nhóm `ai-standard` |
| `RateLimit:TryOnPerMinute` | Không | `2` | Giới hạn/phút/user cho nhóm `ai-tryon` |
| `FashionAi:BaseUrl` | Nếu dùng Lõi AI | `http://127.0.0.1:8100` | URL endpoint FastAPI Lõi AI (`modal deploy modal/fashion_core_modal.py`) |
| `FashionAi:ApiKey` | Nếu dùng Lõi AI | `""` | Khóa `X-AI-Service-Key` trùng `CLOSETMIND_AI_API_KEY` trên Modal |
| `FashionAi:TimeoutSeconds` | Không | `30` | Timeout gọi Lõi AI (nên đặt `90` trên Production để chịu cold start) |
| `Gemini:ApiKey` | Có | `""` | Khóa Gemini chính (Stylist Gemini 4, nhận diện ảnh, tra cứu du lịch) |
| `Gemini:ApiKeys` | Nên có | `""` | Nhiều khóa Gemini xoay vòng, ngăn bằng dấu phẩy |
| `Groq:ApiKey` | Không | `""` | Khóa Groq dự phòng (chỉ dùng khi Gemini lỗi) |
| `TryOn:ProviderOrder:0..2` | Không | `modal,fal,huggingface` | Thứ tự ưu tiên provider Try-On |
| `Modal:EndpointUrl` | Nếu dùng Modal | `""` | URL endpoint FastAPI từ `modal deploy` |
| `Modal:Secret` | Nếu dùng Modal | `""` | Trùng giá trị `TRYON_API_SECRET` trong Modal Secret |
| `Fal:ApiKey` | Nếu dùng fal | `""` | Khóa fal.ai (dự phòng) |
| `Fashn:Token` | Nếu dùng HF | `""` | Hugging Face token (dự phòng) |
| `Cloudinary:CloudName` | Cho Media | `""` | Tên cloud Cloudinary |
| `Cloudinary:ApiKey` | Cho Media | `""` | Cloudinary API Key |
| `Cloudinary:ApiSecret` | Cho Media | `""` | Cloudinary API Secret (chỉ lưu ở Backend) |

---

## Hướng dẫn chạy Backend bằng Visual Studio (`F5`) & Test trên điện thoại thật

### Bước 1 — Thiết lập User Secrets 1 lần cho Visual Studio (`F5`)
Vì `appsettings.json` để trống `Auth:FirebaseProjectId` (để không hardcode ID dự án vào Git), hãy chạy 1 lần trong PowerShell tại thư mục gốc `e:\ClosetMind`:

```powershell
dotnet user-secrets set "Auth:FirebaseProjectId" "<FIREBASE_PROJECT_ID>" --project src/ClosetMind.Api
```

*(Tùy chọn — nếu muốn test tải ảnh món đồ lên Cloudinary và Lớp 2 Phòng chung ngay tại local, nạp thêm 3 secret Cloudinary:)*
```powershell
dotnet user-secrets set "Cloudinary:CloudName" "<CLOUD_NAME>" --project src/ClosetMind.Api
dotnet user-secrets set "Cloudinary:ApiKey" "<API_KEY>" --project src/ClosetMind.Api
dotnet user-secrets set "Cloudinary:ApiSecret" "<API_SECRET>" --project src/ClosetMind.Api
```

### Bước 2 — Mở `ClosetMind.slnx` và bấm `F5` trong Visual Studio
1. Mở `ClosetMind.slnx` bằng Visual Studio, đặt **`ClosetMind.Api`** làm Startup Project (profile mặc định lắng nghe `http://0.0.0.0:5080` ở `Development`).
2. Bấm **`F5`** để chạy Backend.
3. Kiểm tra nhanh trình duyệt hoặc PowerShell:
   ```powershell
   curl.exe http://localhost:5080/health
   # Kỳ vọng: {"status":"ok"}
   ```

### Bước 3 — Kết nối điện thoại Android (Wi-Fi LAN hoặc USB) để test app

- **Cách A — Chung mạng Wi-Fi (không cần cắm dây):**
  1. Lấy IPv4 Wi-Fi máy tính (ví dụ `192.168.4.16`).
  2. Mở cổng `5080` trên Windows Firewall (chạy 1 lần bằng PowerShell Administrator nếu điện thoại chưa gọi tới được):
     ```powershell
     New-NetFirewallRule -DisplayName "ClosetMind API 5080" -Direction Inbound -Protocol TCP -LocalPort 5080 -Action Allow -Profile Private
     ```
  3. Build/chạy app trỏ về `http://<IP_WIFI>:5080`:
     ```powershell
     cd apps/closetmind_app
     flutter run `
       --dart-define=API_BASE_URL=http://<IP_WIFI>:5080 `
       --dart-define=GOOGLE_SERVER_CLIENT_ID=<WEB_CLIENT_ID_FROM_GOOGLE_SERVICES_JSON>
     ```

- **Cách B — Qua cáp USB (`adb reverse`):**
  ```powershell
  adb reverse tcp:5080 tcp:5080
  cd apps/closetmind_app
  flutter run `
    --dart-define=API_BASE_URL=http://127.0.0.1:5080 `
    --dart-define=GOOGLE_SERVER_CLIENT_ID=<WEB_CLIENT_ID_FROM_GOOGLE_SERVICES_JSON>
  ```
  *(Với Android Emulator thì dùng `API_BASE_URL=http://10.0.2.2:5080`, không cần `adb reverse`.)*

---

## Kiểm thử tự động (4 mức)

### 1. Backend `.NET 10` (Build + Mock `ClosetMind.ApiChecks`: 219 checks)
```powershell
dotnet restore ClosetMind.slnx
dotnet build ClosetMind.slnx -c Release
dotnet run -c Release --no-build --project tests/ClosetMind.ApiChecks
```

### 2. Web App (`apps/closetmind_web`: TypeScript + Vite + Vitest 58 tests)
```powershell
cd apps/closetmind_web
npm run build
npx vitest run src
```

### 3. App Flutter (`apps/closetmind_app`: `analyze` + `flutter test` 135 tests + `apk`)
```powershell
cd apps/closetmind_app
flutter analyze
flutter test
flutter build apk --debug
```

### 4. Deploy Firestore Rules & Firebase Hosting
```powershell
firebase deploy --only firestore:rules,hosting --project <FIREBASE_PROJECT_ID>
```

---

## Triển khai Production (Free Tier) & Dự phòng Google Cloud Run

- **Backend `.NET 10` (Render Free Tier Docker):** `https://closetmind-jkn9.onrender.com`
- **Web App (Firebase Hosting Spark Free):** `https://closetmind-9980c.web.app`
- **Virtual Try-On GPU:** Modal Serverless GPU (`FASHN VTON 1.5` trên L4, scale-to-zero)

### Modal Serverless GPU (`FASHN VTON 1.5`)
```powershell
# 1. Tạo secret xác thực Bearer (chỉ chạy 1 lần)
modal secret create closetmind-tryon-secret TRYON_API_SECRET="<STRONG_TRYON_SECRET>"

# 2. Deploy endpoint GPU
modal deploy modal/fashn_vton_modal.py
```

### Google Cloud Run (`.NET 10`)
```powershell
gcloud run deploy closetmind-api `
  --source . `
  --region asia-southeast1 `
  --platform managed `
  --allow-unauthenticated `
  --timeout=300 `
  --max-instances=2 `
  --memory=512Mi `
  --set-env-vars="Auth__Enabled=true,Auth__FirebaseProjectId=<FIREBASE_PROJECT_ID>" `
  --set-secrets="ConfirmationToken__Secret=closetmind-confirm-secret:latest,Groq__ApiKey=closetmind-groq-key:latest,Gemini__ApiKey=closetmind-gemini-key:latest,Modal__EndpointUrl=closetmind-modal-url:latest,Modal__Secret=closetmind-modal-secret:latest,Cloudinary__CloudName=closetmind-cdn-name:latest,Cloudinary__ApiKey=closetmind-cdn-key:latest,Cloudinary__ApiSecret=closetmind-cdn-secret:latest"
```

---

## Nguyên tắc bảo mật & dữ liệu

- **Ảnh cá nhân (`personImage`):** Mặc định lưu cục bộ trên thiết bị người dùng; chỉ gửi tạm qua `/api/try-on` khi có xác nhận đồng ý (consent) rõ ràng. Riêng trong **Phòng thay đồ chung**, ảnh cá nhân bắt buộc tick đủ 2 lớp consent (gửi AI tạm thời + chia sẻ ảnh kết quả cho phòng xem) và tự dọn ảnh kết quả trên Cloudinary khi xóa hoặc đóng phòng.
- **Anti-IDOR:** Endpoint ký upload và xóa media khóa chặt prefix `closetmind/{uid}/` theo `uid` trích xuất từ Firebase JWT đã xác thực.
- **Tách bạch tủ riêng & phòng chung:** `users/{uid}/garments` luôn owner-only; Phòng thay đồ chung chỉ chia sẻ snapshot tối giản (không bao giờ lộ `price`, `wearCount`, `lastWornAt`, `isFavorite`).
- **Lỗi an toàn:** `ApiExceptionHandler` không trả body lỗi thô của provider AI hay stack trace ra client.
