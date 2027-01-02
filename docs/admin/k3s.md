# k3s

`psi`는 단일 노드 k3s 서버를 운영합니다. 서버 설정은 `modules/k3s/`에 있습니다.

## GPU와 캐시

GPU Pod는 `nvidia.com/gpu` 리소스 제한을 지정합니다. 런타임 클래스를 지정하지 않은 GPU Pod에는 MutatingAdmissionPolicy가 `runtimeClassName: nvidia-cdi`를 넣고, 다른 런타임 클래스를 지정한 GPU 요청은 ValidatingAdmissionPolicy가 거부합니다. kubeswap처럼 런타임 클래스를 지정할 수 없는 워크로드도 그대로 GPU를 받습니다. NVIDIA device plugin은 고정된 공식 Helm chart v0.20.1로 설치합니다.

GPU 한 장을 48칸으로 나눠 여러 Pod가 함께 씁니다. 한 칸은 메모리 1GiB로 계산하므로 `nvidia.com/gpu: 18`은 18GiB를 쓰겠다는 뜻입니다. 칸은 스케줄링에만 쓰이며 실제 메모리 사용량을 제한하지 않습니다.

Kubelet은 호스트용 CPU 24개와 메모리 96Gi를 예약합니다. 기본 eviction 설정은 유지합니다. 이는 스케줄링 예산이며 Pod CPU limit이나 호스트 서비스의 전용 CPU 격리는 아닙니다.

containerd 이미지와 snapshot 캐시는 `/workspace/.system/k3s-containerd`를 `/var/lib/rancher/k3s/agent/containerd`에 bind mount합니다. NVMe RAID0의 소모성 캐시이며 XFS project quota는 2TiB입니다. Borg의 `--one-file-system` 백업에서는 제외되며 제어 평면 상태는 루트 파일시스템에 남습니다. Docker data-root는 변경하지 않습니다.

첫 배포는 유지보수 시간에 진행합니다. `/workspace`의 XFS project quota accounting은 `pquota`로 처음 마운트할 때 활성화해야 하므로 기존 마운트의 단순 remount에 의존하지 말고 서비스를 중지한 뒤 unmount/mount 또는 승인된 재부팅을 계획합니다. 기존 containerd 데이터는 bind mount 아래 루트 파일시스템에 숨겨지므로 별도 정리가 필요합니다. k3s와 잔여 컨테이너를 중지하고 기존 데이터를 확인한 뒤 이관 또는 삭제해야 합니다. 마운트된 경로를 삭제하면 새 캐시가 지워지므로 루트 파일시스템의 숨겨진 기존 디렉터리인지 먼저 확인합니다. 캐시를 새로 만들면 이미지를 다시 내려받습니다.

## 모델 입구

모델의 ClusterIP는 `psi` 안에서만 접속됩니다. 다른 장비는 `modules/agentgateway/`가 설정하는 agentgateway를 거칩니다. 주소는 Naru의 `psi` 8100번 포트이고 OpenAI 호환 API입니다.

| 모델 이름 | 경로 |
|---|---|
| `local/glimmer` | `/v1/chat/completions` |
| `local/qwen-tts` | `/v1/audio/speech` |
| `local/qwen-asr` | `/v1/audio/transcriptions` |
| `local/kure-v3` | `/v1/embeddings` |
| `local/kure-reranker-nano` | `/v1/rerank` |

사용자마다 키를 하나씩 발급합니다. 키는 쓰는 쪽에만 두고, 여기에는 키의 SHA-256 해시와 쓸 수 있는 모델을 `modules/agentgateway/clients.nix`에 적습니다. 키는 `openssl rand -hex 32`처럼 무작위로 만듭니다. 사람이 정한 짧은 값은 공개된 해시에서 알아낼 수 있습니다.

```nix
{
  example = {
    hash = "sha256:<64자리 해시>";
    models = [
      "qwen-tts"
      "qwen-asr"
    ];
  };
}
```

요청 기록은 PostgreSQL의 `agentgateway` 데이터베이스에 사용자 이름, 모델, 토큰 수로 남고 대화 내용은 남지 않습니다. 모델을 추가하면 helm 저장소의 Service 주소와 `modules/agentgateway/models.nix`를 함께 바꿉니다.
