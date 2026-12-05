using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;

internal static class OutfitTryOnChecks
{
    private static readonly byte[] PngAlt = Convert.FromBase64String(
        "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEklEQVR42mP8z8BQz0AEwKQAAH8FAwH8V6J6AAAAAElFTkSuQmCC");

    internal static void Add(List<(string Name, Func<Task> Run)> tests)
    {
        tests.Add(("outfit try-on chains tops + bottoms via modal and hits stage cache on repeat or partial swap", async () =>
        {
            using var app = new ApiFactory
            {
                ModalEndpointUrl = "https://closetmind--fashn-vton.modal.run/try-on",
                ModalSecret = "modal-secret-token",
                FashnToken = ""
            };
            var calls = 0;
            var stage1Bytes = Samples.Png;
            var stage2Bytes = PngAlt;

            app.Reply = async (request, ct) =>
            {
                calls++;
                Expect(request.RequestUri!.Host == "closetmind--fashn-vton.modal.run", "Did not call Modal");
                Expect(request.Headers.Authorization?.Parameter == "modal-secret-token", "Missing Modal auth");
                var body = await request.Content!.ReadAsStringAsync(ct);
                if (body.Contains("tops"))
                    return new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(stage1Bytes) };
                return new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(stage2Bytes) };
            };

            using var client = app.CreateClient();
            using var form1 = BuildOutfitForm([("tops", Samples.Png), ("bottoms", Samples.Png)]);
            using var resp1 = await client.PostAsync("/api/try-on/outfit", form1);
            Expect(resp1.StatusCode == HttpStatusCode.OK, $"First outfit call failed: {resp1.StatusCode}");
            Expect(resp1.Headers.GetValues("X-TryOn-Cache").Single() == "MISS", "Expected MISS");
            Expect(resp1.Headers.GetValues("X-TryOn-Stages").Single() == "tops>bottoms", "Expected tops>bottoms");
            Expect((await resp1.Content.ReadAsByteArrayAsync()).SequenceEqual(stage2Bytes), "Unexpected final image");
            Expect(calls == 2, $"Expected 2 stage calls, got {calls}");

            // Repeat identical -> HIT (0 calls)
            using var form2 = BuildOutfitForm([("tops", Samples.Png), ("bottoms", Samples.Png)]);
            using var resp2 = await client.PostAsync("/api/try-on/outfit", form2);
            Expect(resp2.StatusCode == HttpStatusCode.OK, "Repeat failed");
            Expect(resp2.Headers.GetValues("X-TryOn-Cache").Single() == "HIT", "Expected HIT");
            Expect(calls == 2, $"Expected 0 new calls on HIT, got {calls}");

            // Swap bottoms only -> PARTIAL (1 new call, tops reused from SHA-256 cache)
            using var form3 = BuildOutfitForm([("tops", Samples.Png), ("bottoms", PngAlt)]);
            using var resp3 = await client.PostAsync("/api/try-on/outfit", form3);
            Expect(resp3.StatusCode == HttpStatusCode.OK, "Partial swap failed");
            Expect(resp3.Headers.GetValues("X-TryOn-Cache").Single() == "PARTIAL", "Expected PARTIAL");
            Expect(calls == 3, $"Expected 1 new call on partial swap, got {calls}");
        }));

        tests.Add(("outfit try-on routes clothing to modal and shoes to omnitry with bearer auth", async () =>
        {
            using var app = new ApiFactory
            {
                ModalEndpointUrl = "https://closetmind--fashn-vton.modal.run/try-on",
                ModalSecret = "modal-secret",
                OmniTryEndpointUrl = "https://closetmind--omnitry.modal.run/try_on_accessory",
                OmniTrySecret = "omni-secret",
                FashnToken = ""
            };
            var hosts = new List<string>();
            app.Reply = (request, _) =>
            {
                hosts.Add(request.RequestUri!.Host);
                if (request.RequestUri.Host == "closetmind--omnitry.modal.run")
                    Expect(request.Headers.Authorization?.Parameter == "omni-secret", "Missing OmniTry auth");
                return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(Samples.Png) });
            };

            using var client = app.CreateClient();
            using var form = BuildOutfitForm([("shoes", Samples.Png), ("bottoms", Samples.Png), ("tops", Samples.Png)]);
            using var resp = await client.PostAsync("/api/try-on/outfit", form);
            Expect(resp.StatusCode == HttpStatusCode.OK, $"Expected 200, got {resp.StatusCode}");
            Expect(resp.Headers.GetValues("X-TryOn-Stages").Single() == "tops>bottoms>shoes", "Wrong canonical stage order");
            Expect(hosts.SequenceEqual(["closetmind--fashn-vton.modal.run", "closetmind--fashn-vton.modal.run", "closetmind--omnitry.modal.run"]),
                $"Unexpected provider order: {string.Join(',', hosts)}");
        }));

        tests.Add(("outfit try-on gracefully skips shoes when omnitry is unconfigured or returns 503", async () =>
        {
            using var app1 = new ApiFactory
            {
                ModalEndpointUrl = "https://closetmind--fashn-vton.modal.run/try-on",
                ModalSecret = "modal-secret",
                OmniTryEndpointUrl = "",
                FashnToken = ""
            };
            app1.Reply = (_, _) => Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(Samples.Png) });

            using var client1 = app1.CreateClient();
            using var form1 = BuildOutfitForm([("tops", Samples.Png), ("shoes", Samples.Png)]);
            using var resp1 = await client1.PostAsync("/api/try-on/outfit", form1);
            Expect(resp1.StatusCode == HttpStatusCode.OK, "Unconfigured OmniTry should degrade gracefully");
            Expect(resp1.Headers.GetValues("X-TryOn-Partial").Single() == "accessories-skipped", "Missing partial header");
            Expect(resp1.Headers.GetValues("X-TryOn-Stages").Single() == "tops", "Expected tops only");

            using var app2 = new ApiFactory
            {
                ModalEndpointUrl = "https://closetmind--fashn-vton.modal.run/try-on",
                ModalSecret = "modal-secret",
                OmniTryEndpointUrl = "https://closetmind--omnitry.modal.run/try_on_accessory",
                OmniTrySecret = "omni-secret",
                FashnToken = ""
            };
            app2.Reply = (req, _) => req.RequestUri!.Host.Contains("omnitry")
                ? Task.FromResult(new HttpResponseMessage(HttpStatusCode.ServiceUnavailable) { Content = new StringContent("RAW_OMNI_SECRET") })
                : Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(Samples.Png) });

            using var client2 = app2.CreateClient();
            using var form2 = BuildOutfitForm([("tops", Samples.Png), ("shoes", Samples.Png)]);
            using var resp2 = await client2.PostAsync("/api/try-on/outfit", form2);
            Expect(resp2.StatusCode == HttpStatusCode.OK, "503 OmniTry should degrade gracefully");
            Expect(resp2.Headers.GetValues("X-TryOn-Partial").Single() == "accessories-skipped", "Missing partial header on 503");
        }));

        tests.Add(("outfit try-on returns 503 when only shoes requested and omnitry unconfigured", async () =>
        {
            using var app = new ApiFactory { OmniTryEndpointUrl = "", FashnToken = "" };
            using var client = app.CreateClient();
            using var form = BuildOutfitForm([("shoes", Samples.Png)]);
            using var resp = await client.PostAsync("/api/try-on/outfit", form);
            Expect(resp.StatusCode == HttpStatusCode.ServiceUnavailable, $"Expected 503, got {resp.StatusCode}");
        }));

        tests.Add(("outfit try-on validates item limits, slot conflicts, and image bytes before calling providers", async () =>
        {
            using var app = new ApiFactory
            {
                ModalEndpointUrl = "https://closetmind--fashn-vton.modal.run/try-on",
                ModalSecret = "modal-secret"
            };
            var calls = 0;
            app.Reply = (_, _) => { calls++; return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(Samples.Png) }); };
            using var client = app.CreateClient();

            using (var tooMany = BuildOutfitForm([("tops", Samples.Png), ("bottoms", Samples.Png), ("shoes", Samples.Png), ("accessory", Samples.Png), ("accessory", Samples.Png)]))
            {
                using var r = await client.PostAsync("/api/try-on/outfit", tooMany);
                Expect(r.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for 5 items, got {r.StatusCode}");
            }
            using (var conflict = BuildOutfitForm([("one-pieces", Samples.Png), ("tops", Samples.Png)]))
            {
                using var r = await client.PostAsync("/api/try-on/outfit", conflict);
                Expect(r.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for dress+top conflict, got {r.StatusCode}");
            }
            using (var badCat = BuildOutfitForm([("hat", Samples.Png)]))
            {
                using var r = await client.PostAsync("/api/try-on/outfit", badCat);
                Expect(r.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for invalid category, got {r.StatusCode}");
            }
            Expect(calls == 0, $"Validation failure reached provider (calls={calls})");
        }));

        tests.Add(("try-on and try-on/outfit enforce server-side ConsentConfirmed=true", async () =>
        {
            using var app = new ApiFactory
            {
                ModalEndpointUrl = "https://closetmind--fashn-vton.modal.run/try-on",
                ModalSecret = "modal-secret"
            };
            var calls = 0;
            app.Reply = (_, _) => { calls++; return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(Samples.Png) }); };
            using var client = app.CreateClient();

            using var singleNoConsent = new MultipartFormDataContent();
            singleNoConsent.Add(new ByteArrayContent(Samples.Png), "personImage", "person.png");
            singleNoConsent.Add(new ByteArrayContent(Samples.Png), "garmentImage", "garment.png");
            singleNoConsent.Add(new StringContent("tops"), "category");
            singleNoConsent.Add(new StringContent("flat-lay"), "garmentPhotoType");
            singleNoConsent.Add(new StringContent("false"), "consentConfirmed");
            using var r1 = await client.PostAsync("/api/try-on", singleNoConsent);
            Expect(r1.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 on /api/try-on without consent, got {r1.StatusCode}");

            using var outfitNoConsent = BuildOutfitForm([("tops", Samples.Png)], consentConfirmed: false);
            using var r2 = await client.PostAsync("/api/try-on/outfit", outfitNoConsent);
            Expect(r2.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 on /api/try-on/outfit without consent, got {r2.StatusCode}");
            Expect(calls == 0, "Unconsented try-on reached provider");
        }));

        tests.Add(("try-on and garment-recognition reject oversized PNG dimension decompression bomb", async () =>
        {
            var bombPng = (byte[])Samples.Png.Clone();
            // Overwrite PNG IHDR width=8000, height=8000 (big-endian at offsets 16..23)
            bombPng[16] = 0x00; bombPng[17] = 0x00; bombPng[18] = 0x1F; bombPng[19] = 0x40;
            bombPng[20] = 0x00; bombPng[21] = 0x00; bombPng[22] = 0x1F; bombPng[23] = 0x40;

            using var app = new ApiFactory
            {
                ModalEndpointUrl = "https://closetmind--fashn-vton.modal.run/try-on",
                ModalSecret = "modal-secret"
            };
            var calls = 0;
            app.Reply = (_, _) => { calls++; return Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(Samples.Png) }); };
            using var client = app.CreateClient();

            using var tryOnForm = new MultipartFormDataContent();
            tryOnForm.Add(new ByteArrayContent(bombPng), "personImage", "bomb.png");
            tryOnForm.Add(new ByteArrayContent(Samples.Png), "garmentImage", "garment.png");
            tryOnForm.Add(new StringContent("tops"), "category");
            tryOnForm.Add(new StringContent("flat-lay"), "garmentPhotoType");
            tryOnForm.Add(new StringContent("true"), "consentConfirmed");
            using var r1 = await client.PostAsync("/api/try-on", tryOnForm);
            Expect(r1.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for 8000x8000 PNG on try-on, got {r1.StatusCode}");

            using var recForm = new MultipartFormDataContent();
            recForm.Add(new ByteArrayContent(bombPng), "image", "bomb.png");
            using var r2 = await client.PostAsync("/api/garment-recognition", recForm);
            Expect(r2.StatusCode == HttpStatusCode.BadRequest, $"Expected 400 for 8000x8000 PNG on recognition, got {r2.StatusCode}");
            Expect(calls == 0, "Decompression bomb reached provider");
        }));

        tests.Add(("daily try-on and standard AI quotas enforce 429 on misses while cache hits remain free", async () =>
        {
            using var app = new ApiFactory
            {
                ModalEndpointUrl = "https://closetmind--fashn-vton.modal.run/try-on",
                ModalSecret = "modal-secret",
                TryOnDailyPerUser = 2,
                TryOnDailyGlobal = 3,
                StandardDailyPerUser = 1
            };
            app.Reply = (_, _) => Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(Samples.Png) });
            using var client = app.CreateClient();

            // 1. Outfit with 2 stages consumes 2 units (user=2/2, global=2/3)
            using var outfit1 = BuildOutfitForm([("tops", Samples.Png), ("bottoms", PngAlt)]);
            using var ok1 = await client.PostAsync("/api/try-on/outfit", outfit1);
            Expect(ok1.StatusCode == HttpStatusCode.OK, $"First outfit expected 200, got {ok1.StatusCode}");

            // 2. Identical outfit hits cache -> 0 new GPU units -> still 200
            using var outfitCached = BuildOutfitForm([("tops", Samples.Png), ("bottoms", PngAlt)]);
            using var okCached = await client.PostAsync("/api/try-on/outfit", outfitCached);
            Expect(okCached.StatusCode == HttpStatusCode.OK, $"Cached outfit expected 200, got {okCached.StatusCode}");

            // 3. New cache miss exceeds TryOnDailyPerUser=2 -> 429
            using var singleMiss = new MultipartFormDataContent();
            singleMiss.Add(new ByteArrayContent(PngAlt), "personImage", "p2.png");
            singleMiss.Add(new ByteArrayContent(Samples.Png), "garmentImage", "g2.png");
            singleMiss.Add(new StringContent("tops"), "category");
            singleMiss.Add(new StringContent("flat-lay"), "garmentPhotoType");
            singleMiss.Add(new StringContent("true"), "consentConfirmed");
            using var overUser = await client.PostAsync("/api/try-on", singleMiss);
            Expect(overUser.StatusCode == HttpStatusCode.TooManyRequests, $"Expected 429 over daily user cap, got {overUser.StatusCode}");

            // 4. Standard AI daily cap=1 -> 2nd request returns 429
            using var s1 = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            using var s2 = await client.PostAsJsonAsync("/api/outfit-suggestions", Samples.Outfit());
            Expect(s2.StatusCode == HttpStatusCode.TooManyRequests, $"Expected 429 over daily standard cap, got {s2.StatusCode}");
        }));
    }

    private static MultipartFormDataContent BuildOutfitForm(
        IEnumerable<(string Category, byte[] Bytes)> items,
        bool consentConfirmed = true)
    {
        var form = new MultipartFormDataContent();
        form.Add(new ByteArrayContent(Samples.Png), "PersonImage", "person.png");
        form.Add(new StringContent(consentConfirmed ? "true" : "false"), "ConsentConfirmed");
        var i = 0;
        foreach (var (category, bytes) in items)
        {
            var img = new ByteArrayContent(bytes);
            img.Headers.ContentType = new MediaTypeHeaderValue("image/png");
            form.Add(img, "GarmentImages", $"garment_{i}.png");
            form.Add(new StringContent(category), $"Categories[{i}]");
            form.Add(new StringContent("flat-lay"), $"GarmentPhotoTypes[{i}]");
            i++;
        }
        return form;
    }

    private static void Expect(bool condition, string message)
    {
        if (!condition) throw new Exception(message);
    }
}

