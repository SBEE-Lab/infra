{ pkgs }:

let
  clientToken = "agw-models-test-token";
  speechToken = "agw-speech-test-token";
  key = name: token: models: {
    keyHash = "sha256:${builtins.hashString "sha256" token}";
    metadata = { inherit name; };
    allowedModels = models;
  };

  stubModel = pkgs.writers.writePython3 "stub-model" { } ''
    import json
    import time
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def do_POST(self):
            body = self.rfile.read(int(self.headers["content-length"]))
            address = self.connection.getsockname()[0]
            with open("/tmp/seen.json", "w") as seen:
                json.dump([address, self.path, body.decode("latin-1")], seen)
            self.send_response(200)
            if self.path == "/v1/audio/speech":
                self.send_header("content-type", "audio/pcm")
                self.send_header("transfer-encoding", "chunked")
                self.end_headers()
                for part in (b"first", b"later"):
                    self.wfile.write(b"5\r\n" + part + b"\r\n")
                    self.wfile.flush()
                    time.sleep(5)
                self.wfile.write(b"0\r\n\r\n")
                return
            answer = b'{"text": "pong"}'
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(answer)))
            self.end_headers()
            self.wfile.write(answer)


    ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
  '';
in
{
  node = {
    imports = [ ../default.nix ];

    networking.interfaces.lo.ipv4.addresses =
      map
        (address: {
          inherit address;
          prefixLength = 32;
        })
        [
          "10.43.100.10"
          "10.43.100.11"
          "10.43.100.12"
          "10.43.100.13"
          "10.43.100.14"
        ];

    systemd.services.stub-model = {
      wantedBy = [ "multi-user.target" ];
      serviceConfig.ExecStart = stubModel;
    };

    services.agentgateway.settings.llm.policies.apiKey.keys = [
      (key "all" clientToken [ "local/*" ])
      (key "speech" speechToken [ "local/qwen-tts" ])
    ];
  };

  testScript = ''
    def ask(path, flags, token="${clientToken}", output="/tmp/answer"):
        auth = f"-H 'authorization: Bearer {token}' " if token else ""
        return models.succeed(
            f"curl -s -o {output} -w '%{{http_code}}' {auth}{flags} http://127.0.0.1:8100{path}"
        )

    def form_json(**fields):
        return f"-H 'content-type: application/json' -d '{json.dumps(fields)}'"

    def seen():
        return json.loads(models.succeed("cat /tmp/seen.json"))

    ping = {"messages": [{"role": "user", "content": "ping"}]}
    rerank = {"query": "ping", "documents": ["pong"]}

    models.wait_for_unit("stub-model.service")
    models.wait_for_open_port(8000)
    models.wait_for_open_port(8100)

    with subtest("each local name reaches its own address under the name that the model serves"):
        for name, path, address, upstream in [
            ("glimmer", "/v1/chat/completions", "10.43.100.10", "muse-glimmer-1.5-30b"),
            ("qwen-tts", "/v1/audio/speech", "10.43.100.11", "Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice"),
            ("kure-v3", "/v1/embeddings", "10.43.100.13", "kure-v3"),
            ("kure-reranker-nano", "/v1/rerank", "10.43.100.14", "kure-reranker-nano"),
        ]:
            ask(path, form_json(model=f"local/{name}", input="ping", **(ping if name == "glimmer" else {}), **(rerank if path == "/v1/rerank" else {})))
            at, asked, sent = seen()
            assert (at, asked, json.loads(sent)["model"]) == (address, path, upstream), seen()

    with subtest("a recording goes to the recognizer with the model name replaced in the form"):
        models.succeed("echo sound > /tmp/a.wav")
        form = "-F model=local/qwen-asr -F file=@/tmp/a.wav"
        assert ask("/v1/audio/transcriptions", form) == "200"
        at, _, sent = seen()
        assert at == "10.43.100.12" and "Qwen/Qwen3-ASR-1.7B" in sent and "sound" in sent, seen()
        assert "local/qwen-asr" not in sent, sent

    with subtest("speech is passed on before the model has finished it"):
        speech = form_json(model="local/qwen-tts", input="ping", response_format="pcm")
        models.fail(f"timeout 3 curl -sN -o /tmp/early -H 'authorization: Bearer ${clientToken}' {speech}"
            + " http://127.0.0.1:8100/v1/audio/speech")
        assert models.succeed("cat /tmp/early") == "first"

    with subtest("a client needs a key and gets only its own models"):
        assert ask("/v1/audio/speech", speech, token=None) == "401"
        assert ask("/v1/audio/speech", speech, token="wrong") == "401"
        assert ask("/v1/audio/speech", speech, token="${speechToken}") == "200"
        assert ask("/v1/chat/completions", form_json(model="local/glimmer", **ping), token="${speechToken}") == "403"

    with subtest("the port is open on naru only"):
        stranger.wait_for_unit("multi-user.target")
        stranger.fail("curl -s --connect-timeout 5 http://models:8100/v1/models")
  '';
}
