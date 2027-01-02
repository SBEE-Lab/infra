# Fixed Service addresses in SBEE-Lab/helm, releases/psi/ai.
{
  glimmer = {
    address = "10.43.100.10";
    upstream = "muse-glimmer-1.5-30b";
  };
  qwen-tts = {
    address = "10.43.100.11";
    upstream = "Qwen/Qwen3-TTS-12Hz-1.7B-CustomVoice";
  };
  qwen-asr = {
    address = "10.43.100.12";
    upstream = "Qwen/Qwen3-ASR-1.7B";
  };
  kure-v3 = {
    address = "10.43.100.13";
    upstream = "kure-v3";
  };
  kure-reranker-nano = {
    address = "10.43.100.14";
    upstream = "kure-reranker-nano";
  };
}
