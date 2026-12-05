using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

internal static class M1bChecks
{
    internal static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("try-on uses modal primary provider with bearer auth and caches identical inputs", async () =>
        {
            using var app = new ApiFactory
            {
                ModalEndpointUrl = "https://closetmind--fashn-vton.modal.run/try-on",
                ModalSecret = "modal-secret-token",
                FashnToken = ""
            };
            var calls = 0;
            app.Reply = async (request, ct) =>
            {
                calls++;
                Expect(request.RequestUri!.Host == "closetmind--fashn-vton.modal.run", "Did not call Modal primary");
                Expect(request.Headers.Authorization?.Scheme == "Bearer" && request.Headers.Authorization.Parameter == "modal-secret-token", "Missing Modal bearer auth");
                var body = await request.Content!.ReadAsStringAsync(ct);
                Expect(body.Contains("name=person_image") || body.Contains("name=\"person_image\""), "Missing person_image part");
                Expect(body.Contains("name=garment_image") || body.Contains("name=\"garment_image\""), "Missing garment_image part");
                return new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(Samples.Png) };
            };

            using var client = app.CreateClient();
            using var form1 = Samples.TryOn("tops");
            using var resp1 = await client.PostAsync("/api/try-on", form1);
            Expect(resp1.StatusCode == HttpStatusCode.OK, $"First Modal call failed: {resp1.StatusCode}");
            Expect(resp1.Headers.GetValues("X-TryOn-Cache").Single() == "MISS", "First call should be cache MISS");
            Expect((await resp1.Content.ReadAsByteArrayAsync()).SequenceEqual(Samples.Png), "Wrong Modal image bytes");

            using var form2 = Samples.TryOn("tops");
            using var resp2 = await client.PostAsync("/api/try-on", form2);
            Expect(resp2.StatusCode == HttpStatusCode.OK, $"Cached call failed: {resp2.StatusCode}");
            Expect(resp2.Headers.GetValues("X-TryOn-Cache").Single() == "HIT", "Second identical call should be cache HIT");
            Expect(calls == 1, $"Cache hit still called provider (calls={calls})");

            using var form3 = Samples.TryOn("bottoms");
            using var resp3 = await client.PostAsync("/api/try-on", form3);
            Expect(resp3.StatusCode == HttpStatusCode.OK && resp3.Headers.GetValues("X-TryOn-Cache").Single() == "MISS", "Different category reused wrong cache entry");
            Expect(calls == 2, "Different category did not call provider");
        }));

        tests.Add(("try-on falls back from modal 429 to fal and enforces fal.media allowlist", async () =>
        {
            using var app = new ApiFactory
            {
                ModalEndpointUrl = "https://closetmind--fashn-vton.modal.run/try-on",
                ModalSecret = "modal-secret",
                FalApiKey = "fal-key-123",
                FashnToken = ""
            };
            var hosts = new List<string>();
            app.Reply = (request, _) =>
            {
                hosts.Add(request.RequestUri!.Host);
                if (request.RequestUri.Host == "closetmind--fashn-vton.modal.run")
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.TooManyRequests) { Content = new StringContent("MODAL_SECRET_RAW") });
                if (request.RequestUri.Host == "fal.run")
                {
                    Expect(request.Headers.Authorization?.Scheme == "Key" && request.Headers.Authorization.Parameter == "fal-key-123", "Missing Fal Key auth");
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                    {
                        Content = JsonContent.Create(new { images = new[] { new { url = "https://v3.fal.media/files/tryon/result.png" } } })
                    });
                }
                if (request.RequestUri.Host == "v3.fal.media")
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(Samples.Png) });
                throw new Exception($"Unexpected host: {request.RequestUri.Host}");
            };

            using var client = app.CreateClient();
            using var form = Samples.TryOn();
            using var response = await client.PostAsync("/api/try-on", form);
            Expect(response.StatusCode == HttpStatusCode.OK, $"Fallback to Fal failed: {response.StatusCode}");
            Expect(hosts.SequenceEqual(["closetmind--fashn-vton.modal.run", "fal.run", "v3.fal.media"]), $"Unexpected fallback sequence: {string.Join(',', hosts)}");
        }));

        tests.Add(("try-on blocks fal SSRF image URL and falls back to huggingface", async () =>
        {
            using var app = new ApiFactory
            {
                ModalEndpointUrl = "",
                FalApiKey = "fal-key-123",
                FashnToken = "hf-token"
            };
            var hosts = new List<string>();
            app.Reply = (request, ct) =>
            {
                hosts.Add(request.RequestUri!.Host);
                if (request.RequestUri.Host == "fal.run")
                    return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
                    {
                        Content = JsonContent.Create(new { images = new[] { new { url = "https://evil.example.com/internal.png" } } })
                    });
                Expect(request.RequestUri.Host != "evil.example.com", "SSRF URL was fetched");
                return Samples.FashnReply(request, ct);
            };

            using var client = app.CreateClient();
            using var form = Samples.TryOn();
            using var response = await client.PostAsync("/api/try-on", form);
            Expect(response.StatusCode == HttpStatusCode.OK, $"Fallback to HF after Fal SSRF failed: {response.StatusCode}");
            Expect(hosts[0] == "fal.run" && hosts.Contains("fashn-ai-fashn-vton-1-5.hf.space") && !hosts.Contains("evil.example.com"), "Unexpected SSRF fallback behavior");
        }));

        tests.Add(("try-on caller cancellation during modal never starts fallback", async () =>
        {
            using var app = new ApiFactory
            {
                ModalEndpointUrl = "https://closetmind--fashn-vton.modal.run/try-on",
                ModalSecret = "modal-secret",
                FalApiKey = "fal-key-123",
                FashnToken = ""
            };
            var started = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
            var calls = 0;
            app.Reply = async (_, ct) =>
            {
                calls++;
                started.TrySetResult();
                await Task.Delay(Timeout.Infinite, ct);
                throw new Exception("Unreachable");
            };
            using var client = app.CreateClient();
            using var form = Samples.TryOn();
            using var cts = new CancellationTokenSource();
            var pending = client.PostAsync("/api/try-on", form, cts.Token);
            await started.Task.WaitAsync(TimeSpan.FromSeconds(5));
            cts.Cancel();
            try
            {
                using var resp = await pending;
                Expect((int)resp.StatusCode == 499, $"Expected 499, got {resp.StatusCode}");
            }
            catch (OperationCanceledException) when (cts.IsCancellationRequested) { }
            Expect(calls == 1, $"Cancellation triggered fallback (calls={calls})");
        }));

        tests.Add(("media upload-signature signs valid cloudinary SHA-1 locked to user folder", async () =>
        {
            var clock = new TestTimeProvider(new DateTimeOffset(2026, 11, 23, 12, 0, 0, TimeSpan.Zero));
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key,
                Time = clock,
                CloudinaryCloudName = "demo-cloud",
                CloudinaryApiKey = "cloud-key",
                CloudinaryApiSecret = "cloud-secret-xyz"
            };
            using var client = app.CreateClient();
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, "user-42"));

            using var response = await client.PostAsJsonAsync("/api/media/upload-signature", new { purpose = "garments" });
            Expect(response.StatusCode == HttpStatusCode.OK, $"Expected 200, got {response.StatusCode}");
            Expect(response.Headers.CacheControl?.NoStore == true, "Signature response should be no-store");
            var body = await response.Content.ReadFromJsonAsync<JsonElement>();
            var folder = body.GetProperty("folder").GetString()!;
            var publicId = body.GetProperty("publicId").GetString()!;
            var timestamp = body.GetProperty("timestamp").GetInt64();
            var allowedFormats = body.GetProperty("allowedFormats").GetString()!;
            var transformation = body.GetProperty("transformation").GetString()!;
            var signature = body.GetProperty("signature").GetString()!;

            Expect(folder == "closetmind/user-42/garments", $"Wrong folder: {folder}");
            Expect(body.GetProperty("fullPublicId").GetString() == $"{folder}/{publicId}", "Wrong fullPublicId");
            Expect(body.GetProperty("uploadUrl").GetString() == "https://api.cloudinary.com/v1_1/demo-cloud/image/upload", "Wrong uploadUrl");
            Expect(timestamp == clock.GetUtcNow().ToUnixTimeSeconds(), "Wrong timestamp");
            Expect(transformation == "c_limit,w_1600,h_1600,q_auto:good", $"Wrong transformation: {transformation}");

            var canonical = $"allowed_formats={allowedFormats}&folder={folder}&public_id={publicId}&timestamp={timestamp}&transformation={transformation}cloud-secret-xyz";
            var expectedSig = Convert.ToHexStringLower(SHA1.HashData(Encoding.UTF8.GetBytes(canonical)));
            Expect(signature == expectedSig, "Cloudinary SHA-1 signature mismatch");

            using var presetApp = new ApiFactory
            {
                Time = clock,
                CloudinaryCloudName = "demo-cloud",
                CloudinaryApiKey = "cloud-key",
                CloudinaryApiSecret = "cloud-secret-xyz",
                CloudinaryUploadPreset = "closetmind_signed"
            };
            using var presetClient = presetApp.CreateClient();
            using var presetResp = await presetClient.PostAsJsonAsync("/api/media/upload-signature", new { purpose = "garments" });
            Expect(presetResp.StatusCode == HttpStatusCode.OK, "Preset signature failed");
            var presetBody = await presetResp.Content.ReadFromJsonAsync<JsonElement>();
            Expect(presetBody.GetProperty("uploadPreset").GetString() == "closetmind_signed", "Missing uploadPreset");
        }));

        tests.Add(("media upload-signature rejects personal photo purpose and missing config", async () =>
        {
            using var app = new ApiFactory
            {
                CloudinaryCloudName = "demo-cloud",
                CloudinaryApiKey = "cloud-key",
                CloudinaryApiSecret = "cloud-secret-xyz"
            };
            using var client = app.CreateClient();
            using var bad = await client.PostAsJsonAsync("/api/media/upload-signature", new { purpose = "person" });
            Expect(bad.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for person purpose, got {bad.StatusCode}");

            using var unconfigured = new ApiFactory();
            using var client2 = unconfigured.CreateClient();
            using var missing = await client2.PostAsJsonAsync("/api/media/upload-signature", new { purpose = "garments" });
            Expect(missing.StatusCode == HttpStatusCode.ServiceUnavailable, $"Expected 503 when Cloudinary missing, got {missing.StatusCode}");
        }));

        tests.Add(("media delete enforces ownership anti-IDOR and signs cloudinary destroy", async () =>
        {
            var clock = new TestTimeProvider(new DateTimeOffset(2026, 11, 23, 12, 0, 0, TimeSpan.Zero));
            using var rsa = RSA.Create(2048);
            var key = new RsaSecurityKey(rsa) { KeyId = "k1" };
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = key,
                Time = clock,
                CloudinaryCloudName = "demo-cloud",
                CloudinaryApiKey = "cloud-key",
                CloudinaryApiSecret = "cloud-secret-xyz"
            };
            var calls = 0;
            app.Reply = async (request, ct) =>
            {
                calls++;
                Expect(request.RequestUri!.ToString() == "https://api.cloudinary.com/v1_1/demo-cloud/image/destroy", "Wrong destroy URL");
                var form = await request.Content!.ReadAsStringAsync(ct);
                Expect(form.Contains("invalidate=true") && form.Contains("api_key=cloud-key"), "Missing destroy parameters");
                return new HttpResponseMessage(HttpStatusCode.OK) { Content = JsonContent.Create(new { result = "ok" }) };
            };

            using var client = app.CreateClient();
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", MintJwt(key, "user-a"));

            foreach (var forbiddenId in new[] { "closetmind/user-b/garments/item1", "closetmind/user-a/garments/../user-b/x", "closetmind/user-a/person/selfie" })
            {
                using var req = new HttpRequestMessage(HttpMethod.Delete, "/api/media") { Content = JsonContent.Create(new { publicId = forbiddenId }) };
                using var resp = await client.SendAsync(req);
                Expect(resp.StatusCode == HttpStatusCode.Forbidden, $"IDOR/path not blocked for {forbiddenId}: {resp.StatusCode}");
            }
            Expect(calls == 0, "Forbidden delete reached Cloudinary");

            using var validReq = new HttpRequestMessage(HttpMethod.Delete, "/api/media")
            {
                Content = JsonContent.Create(new { publicId = "closetmind/user-a/garments/item123" })
            };
            using var validResp = await client.SendAsync(validReq);
            Expect(validResp.StatusCode == HttpStatusCode.OK, $"Owned delete failed: {validResp.StatusCode}");
            var result = await validResp.Content.ReadFromJsonAsync<JsonElement>();
            Expect(result.GetProperty("deleted").GetBoolean() && result.GetProperty("status").GetString() == "ok" && calls == 1, "Wrong delete response");
        }));

        tests.Add(("media endpoints require authentication when auth is enabled", async () =>
        {
            using var rsa = RSA.Create(2048);
            using var app = new ApiFactory
            {
                RequireAuth = true,
                SigningKey = new RsaSecurityKey(rsa) { KeyId = "k1" },
                CloudinaryCloudName = "demo-cloud",
                CloudinaryApiKey = "cloud-key",
                CloudinaryApiSecret = "cloud-secret-xyz"
            };
            using var client = app.CreateClient();
            using var sign = await client.PostAsJsonAsync("/api/media/upload-signature", new { purpose = "garments" });
            Expect(sign.StatusCode == HttpStatusCode.Unauthorized, $"Expected 401 on upload-signature, got {sign.StatusCode}");
            using var delReq = new HttpRequestMessage(HttpMethod.Delete, "/api/media") { Content = JsonContent.Create(new { publicId = "closetmind/u/garments/1" }) };
            using var del = await client.SendAsync(delReq);
            Expect(del.StatusCode == HttpStatusCode.Unauthorized, $"Expected 401 on delete, got {del.StatusCode}");
        }));
    }

    private static string MintJwt(SecurityKey key, string uid, string projectId = "closetmind-test")
    {
        var now = DateTimeOffset.UtcNow;
        return new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = $"https://securetoken.google.com/{projectId}",
            Audience = projectId,
            Claims = new Dictionary<string, object> { ["sub"] = uid, ["user_id"] = uid },
            NotBefore = now.AddMinutes(-10).UtcDateTime,
            Expires = now.AddMinutes(30).UtcDateTime,
            SigningCredentials = new SigningCredentials(key, SecurityAlgorithms.RsaSha256)
        });
    }

    private static void Expect(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }
}
