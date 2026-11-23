# ClosetMind v2 — Backend API (.NET 10) & Modal Serverless GPU

Backend Web API **.NET 10** gọn nhẹ phục vụ ứng dụng Flutter **ClosetMind** (tủ đồ thông minh, gợi ý phối đồ theo bối cảnh, thử đồ ảo 2D và quản lý media an toàn).

- **Auth & Database:** Ứng dụng Flutter dùng trực tiếp **Firebase Auth** và **Cloud Firestore** (Spark Free). Backend xác thực **Firebase ID Token** (RS256) trên mọi endpoint nghiệp vụ.
- **Media Storage:** **Cloudinary Free Tier** với cơ chế **Signed Upload** (Backend chỉ ký chữ ký SHA-1, khóa chặt thư mục `closetmind/{uid}/{garments|tryon-results}`, không nhận ảnh người cá nhân).
- **Virtual Try-On:** Chuỗi provider `ITryOnProvider` có cache SHA-256 trong bộ nhớ (`X-TryOn-Cache: HIT|MISS`) và fallback tự động khi lỗi tạm thời: **Modal Serverless GPU (FASHN VTON 1.5)** → **fal.ai** → **Hugging Face Space**.
- **Deploy:** Container `.NET 10` chạy trên **Google Cloud Run**; GPU thử đồ chạy scale-to-zero trên **Modal**.

---

## Các endpoint chính

| Method | Path | Auth | Rate Limit | Mục đích |
| --- | --- | --- | --- | --- |
| `GET` | `/health` | Không | Không | Liveness / startup probe cho Cloud Run |
| `POST` | `/api/outfit-suggestions` | Bearer Firebase JWT | `ai-standard` (30/phút/user) | Gợi ý 1–3 bộ phối đồ qua Groq + trích xuất sở thích cần xác nhận |
| `POST` | `/api/outfit-suggestions/confirm-preferences` | Bearer Firebase JWT | `ai-standard` (30/phút/user) | Xác minh `confirmationToken` HMAC-SHA256 stateless theo `uid` |
| `POST` | `/api/try-on` | Bearer Firebase JWT | `ai-tryon` (6/phút/user) | Thử đồ ảo 2D (multipart `personImage`, `garmentImage`, `category`, `garmentPhotoType`) |
| `POST` | `/api/media/upload-signature` | Bearer Firebase JWT | `ai-standard` (30/phút/user) | Cấp chữ ký Signed Upload Cloudinary cho `garments` hoặc `tryon-results` |
| `DELETE` | `/api/media` | Bearer Firebase JWT | `ai-standard` (30/phút/user) | Xóa ảnh trên Cloudinary (kiểm tra anti-IDOR đúng prefix `closetmind/{uid}/`) |

---

## Cấu hình biến môi trường

Không đặt khóa bí mật trong `appsettings.json`, `Dockerfile` hoặc Git.
- **Local Development:** Dùng `dotnet user-secrets` (`UserSecretsId: closetmind-ai-api-local`) hoặc biến môi trường.
- **Production (Cloud Run):** Truyền qua **Cloud Run Environment Variables / Secret Manager**. App sẽ **fail-fast lúc khởi động** ở môi trường `Production` nếu `Auth:Enabled=false`, thiếu `Auth:FirebaseProjectId`, hoặc thiếu `ConfirmationToken:Secret`.

| Biến môi trường | Bắt buộc (Prod) | Mặc định | Ghi chú |
| --- | --- | --- | --- |
| `Auth__Enabled` | Có (`true`) | `true` | Chỉ cho phép `false` khi test cục bộ ở `Development` |
| `Auth__FirebaseProjectId` | Có | `""` | Firebase Project ID để xác thực `iss` & `aud` |
| `ConfirmationToken__Secret` | Có | `""` | Chuỗi bí mật ≥ 32 ký tự cho HMAC-SHA256 |
| `ConfirmationToken__TtlMinutes` | Không | `60` | Thời hạn hiệu lực của `confirmationToken` |
| `Cors__AllowedOrigins__0` | Tùy chọn | `[]` | Danh sách origin được phép (nếu gọi từ web) |
| `RateLimit__StandardPerMinute` | Không | `30` | Giới hạn/phút/user cho nhóm `ai-standard` |
| `RateLimit__TryOnPerMinute` | Không | `6` | Giới hạn/phút/user cho nhóm `ai-tryon` |
| `Groq__ApiKey` | Cho phối đồ | `""` | Khóa Groq API |
| `Groq__Model` | Không | `openai/gpt-oss-20b` | Model hỗ trợ Structured Outputs |
| `TryOn__ProviderOrder__0..2` | Không | `modal,fal,huggingface` | Thứ tự ưu tiên provider Try-On |
| `TryOn__CacheTtlMinutes` | Không | `30` | TTL cache kết quả Try-On theo SHA-256 |
| `TryOn__CacheSizeLimitMb` | Không | `64` | Giới hạn RAM cho cache ảnh kết quả |
| `Modal__EndpointUrl` | Nếu dùng Modal | `""` | URL endpoint FastAPI từ `modal deploy` |
| `Modal__Secret` | Nếu dùng Modal | `""` | Trùng giá trị `TRYON_API_SECRET` trong Modal Secret |
| `Fal__ApiKey` | Nếu dùng fallback fal | `""` | Khóa fal.ai (dự phòng) |
| `Fashn__Token` | Nếu dùng fallback HF | `""` | Hugging Face token (dự phòng) |
| `Cloudinary__CloudName` | Cho Media | `""` | Tên cloud Cloudinary |
| `Cloudinary__ApiKey` | Cho Media | `""` | Cloudinary API Key |
| `Cloudinary__ApiSecret` | Cho Media | `""` | Cloudinary API Secret (chỉ lưu ở Backend) |

---

## Chạy và kiểm thử cục bộ

### 1. Build & chạy bộ test HTTP mock (`ClosetMind.ApiChecks`)

```powershell
dotnet restore ClosetMind.slnx
dotnet build ClosetMind.slnx -c Release
dotnet run -c Release --no-build --project tests/ClosetMind.ApiChecks
```

`ClosetMind.ApiChecks` chạy trên `TestServer` in-memory với khóa RSA giả lập và HTTP mock cho provider (không tốn quota AI, không cần kết nối mạng).

### 2. Chạy API local

```powershell
dotnet run --project src/ClosetMind.Api -- --environment Development
```

### 3. Build & chạy thử Docker container cục bộ

```powershell
docker build -t closetmind-api:local .
docker run --rm -p 8080:8080 `
  -e Auth__FirebaseProjectId="<FIREBASE_PROJECT_ID>" `
  -e ConfirmationToken__Secret="<STRONG_SECRET_32_CHARS_MIN>" `
  closetmind-api:local
```

Kiểm tra nhanh health endpoint:

```powershell
curl.exe http://localhost:8080/health
```

---

## Triển khai Modal Serverless GPU (FASHN VTON 1.5)

Script độc lập nằm tại `modal/fashn_vton_modal.py`, tận dụng Modal Free Tier ($30/tháng), lưu trọng số model trong Modal Volume `closetmind-fashn-weights`, và tự scale-to-zero sau 90 giây rảnh.

```powershell
# 1. Tạo secret xác thực Bearer (chỉ chạy 1 lần)
modal secret create closetmind-tryon-secret TRYON_API_SECRET="<STRONG_TRYON_SECRET>"

# 2. Deploy endpoint GPU (chỉ chạy khi sẵn sàng deploy live)
modal deploy modal/fashn_vton_modal.py
```

Sau khi deploy, lấy URL endpoint trả về gán vào `Modal__EndpointUrl` và dùng đúng `<STRONG_TRYON_SECRET>` cho `Modal__Secret` trên Cloud Run.

---

## Triển khai Google Cloud Run

> **Lưu ý:** Chỉ chạy lệnh deploy khi đã sẵn sàng đưa lên môi trường thật và đã kiểm soát cấu hình secret/budget.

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
  --set-secrets="ConfirmationToken__Secret=closetmind-confirm-secret:latest,Groq__ApiKey=closetmind-groq-key:latest,Modal__EndpointUrl=closetmind-modal-url:latest,Modal__Secret=closetmind-modal-secret:latest,Cloudinary__CloudName=closetmind-cdn-name:latest,Cloudinary__ApiKey=closetmind-cdn-key:latest,Cloudinary__ApiSecret=closetmind-cdn-secret:latest"
```

- `--allow-unauthenticated` mở tầng HTTP của Cloud Run để app Flutter gửi **Firebase ID Token** vào xác thực ở middleware ASP.NET Core.
- `--timeout=300` đảm bảo đủ thời gian cho luồng Virtual Try-On (tính cả cold start GPU).
- `--max-instances=2` giúp giữ chi phí an toàn trong hạn mức Free Tier.

---

## Nguyên tắc bảo mật & dữ liệu

- **Ảnh cá nhân (`personImage`):** Mặc định lưu cục bộ trên thiết bị người dùng; chỉ gửi tạm qua `/api/try-on` khi có xác nhận đồng ý (consent) rõ ràng. Cả `.NET 10` lẫn Modal chỉ xử lý trong RAM, không ghi ảnh người dùng xuống ổ đĩa hay Cloudinary.
- **Anti-IDOR:** Endpoint ký upload và xóa media khóa chặt prefix `closetmind/{uid}/` theo `uid` trích xuất từ Firebase JWT đã xác thực.
- **Lỗi an toàn:** `ApiExceptionHandler` không trả body lỗi thô của provider AI hay stack trace ra client.
