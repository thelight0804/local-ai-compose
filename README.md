# local-ai-compose

RTX 3080 + Docker Compose로 구축하는 **하이브리드 로컬 AI 서버**.  
Ollama(로컬 LLM) + Open WebUI(통합 UI) + SearXNG(웹 검색)를 한 번에 실행하고,
필요할 때 Claude/OpenAI 클라우드 API로 즉시 스위칭합니다.

## 아키텍처

```
[브라우저 / Tailscale]
         │  (포트 3000)
         ▼
   ┌──────────────┐
   │  Open WebUI  │  ← 통합 허브: UI, 모델 스위칭, RAG, 웹 검색
   └──┬──┬──┬─────┘
      │  │  └── (외부 HTTPS) ──→ [Claude / OpenAI API]  클라우드 LLM
      │  └───── (내부 :8080) ──→ [SearXNG]              웹 검색
      └──────── (내부 :11434)──→ [Ollama + RTX 3080]    로컬 LLM
```

3개 서비스는 `ai-network` Docker bridge로 연결되어 서비스 이름(`ollama`, `searxng`)으로 내부 DNS 해석됩니다. 외부에 직접 노출되는 포트는 Open WebUI(3000)입니다.

## 사전 요구사항

| 항목 | 설치 링크 |
|------|-----------|
| Docker Desktop (WSL2 백엔드) | [docker.com/products/docker-desktop](https://www.docker.com/products/docker-desktop/) |
| NVIDIA Container Toolkit | [docs.nvidia.com/datacenter/cloud-native](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/install-guide.html) |
| NVIDIA 드라이버 (최신) | Windows Update 또는 [nvidia.com/drivers](https://www.nvidia.com/drivers) |
| Git | [git-scm.com](https://git-scm.com) |

## 빠른 시작 (자동)

**모델 파일을 저장할 드라이브에 클론하세요.**  
`data/` 폴더가 프로젝트 상대 경로로 생성되어 모든 데이터(모델, DB, 벡터)가 해당 드라이브에 저장됩니다.

```powershell
git clone https://github.com/your-repo/local-ai-compose.git D:\local-ai-compose
cd D:\local-ai-compose

# 모든 설치 과정을 자동으로 수행 (환경변수 생성 → 기동 → 모델 다운로드)
.\setup.ps1
```

> PowerShell 실행 정책 오류 시: `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`

## 수동 설치

자동 스크립트 대신 단계별로 진행하고 싶은 경우:

**1. 환경변수 파일 생성**

```powershell
Copy-Item .env.example .env
```

`.env`에서 아래 두 값을 채웁니다:

| 변수 | 설명 | 생성 방법 (WSL/Linux) |
|------|------|-----------------------|
| `WEBUI_SECRET_KEY` | 세션 서명 비밀키 | `openssl rand -hex 32` |
| `SEARXNG_SECRET` | SearXNG 내부 비밀키 | `openssl rand -hex 32` |

**2. 컨테이너 기동**

```powershell
docker compose up -d
```

**3. 관리자 계정 생성 (최초 1회)**

> `.env`의 `ENABLE_SIGNUP=false` 상태에서는 최초 관리자 계정도 생성이 차단됩니다.  
> 아래 절차를 따르세요.

```powershell
# 1) 가입 일시 허용
(Get-Content .env) -replace 'ENABLE_SIGNUP=false','ENABLE_SIGNUP=true' | Set-Content .env
docker compose up -d --force-recreate open-webui

# 2) http://localhost:3000 에서 관리자 계정 생성 (첫 번째 가입자가 자동으로 Admin)

# 3) 생성 완료 후 즉시 차단 복원
(Get-Content .env) -replace 'ENABLE_SIGNUP=true','ENABLE_SIGNUP=false' | Set-Content .env
docker compose up -d --force-recreate open-webui
```

**4. 모델 다운로드**

```powershell
# RAG 임베딩 모델 (274MB)
docker exec -it ollama ollama pull nomic-embed-text

# 메인 LLM — RTX 3080 10GB VRAM 최적화 (4.9GB)
docker exec -it ollama ollama pull llama3.1:8b
```

## 초기 세팅 가이드 (브라우저)

관리자 계정으로 로그인 후 아래 설정을 진행하세요.

### RAG 임베딩 모델 등록

**Admin Panel → Settings → Documents**
- Embedding Model Engine: `Ollama`
- Embedding Model: `nomic-embed-text`
- → Save

### 웹 검색 활성화

채팅창 하단 **도구 아이콘 → Web Search** 토글 ON  
또는 Admin Panel → Settings → Web Search → Enable Web Search: ON

### 클라우드 API 연동 (Claude / OpenAI)

`.env` 파일을 편집하고 `docker compose up -d --force-recreate open-webui`로 적용합니다:

```env
# Claude 사용 시 (Open WebUI가 Anthropic URL을 자동 감지)
OPENAI_API_BASE_URL=https://api.anthropic.com/v1
OPENAI_API_KEY=sk-ant-api03-...

# OpenAI 사용 시
OPENAI_API_BASE_URL=https://api.openai.com/v1
OPENAI_API_KEY=sk-...
```

두 서비스를 동시에 사용하려면: 하나는 `.env`에, 나머지는  
**Admin Panel → Settings → Connections → OpenAI API** 에서 추가 연결을 등록합니다.

## 서비스 포트

| 서비스 | 컨테이너 포트 | 호스트 포트 | 용도 |
|--------|-------------|-------------|------|
| Open WebUI | 8080 | **3000** | 메인 접속 (Tailscale 외부 노출 대상) |
| Ollama API | 11434 | 11434 | 디버그 / 직접 API 호출 |
| SearXNG | 8080 | 8888 | 관리 / 디버그 |

## 모델 관리

```powershell
# 설치된 모델 목록 확인
docker exec -it ollama ollama list

# 모델 추가 설치 예시
docker exec -it ollama ollama pull gemma3:12b       # Google Gemma 3 12B
docker exec -it ollama ollama pull qwen2.5:7b       # Alibaba Qwen 2.5 7B
docker exec -it ollama ollama pull mistral:7b       # Mistral 7B

# 모델 삭제
docker exec -it ollama ollama rm <모델명>

# 실행 중인 모델 확인 (VRAM 사용 중인 모델)
docker exec -it ollama ollama ps
```

## 운영 명령어

```powershell
# 상태 확인
docker compose ps

# 로그 실시간 확인 (전체)
docker compose logs -f

# 특정 서비스 로그
docker compose logs -f open-webui
docker compose logs -f ollama

# 서비스 중지 (데이터 보존)
docker compose down

# 이미지 업데이트 후 재기동
docker compose pull
docker compose up -d

# GPU 사용 현황 확인
docker exec ollama nvidia-smi --query-gpu=name,memory.used,memory.total,utilization.gpu --format=csv
```

## 트러블슈팅

### 관리자 계정 생성 시 403 오류

`ENABLE_SIGNUP=false` 설정이 최초 관리자 생성도 차단합니다.  
→ **수동 설치** 섹션의 3단계(관리자 계정 생성 절차)를 따르세요.

### GPU가 인식되지 않을 때

```powershell
# 호스트에서 GPU 확인
nvidia-smi

# 컨테이너 내부에서 GPU 확인
docker exec ollama nvidia-smi
```

오류 발생 시 NVIDIA Container Toolkit 설치 여부와 Docker Desktop의 WSL2 통합 설정을 확인하세요.

### Open WebUI에서 Ollama 연결 실패

```powershell
# Ollama 컨테이너가 실행 중인지 확인
docker compose ps ollama

# open-webui → ollama 내부 네트워크 통신 확인
docker exec open-webui python3 -c "import urllib.request; print(urllib.request.urlopen('http://ollama:11434').read().decode())"
```

### SearXNG 웹 검색이 동작하지 않을 때

`searxng/settings.yml`의 `search.formats`에 `json`이 포함되어 있는지 확인합니다.  
없으면 Open WebUI가 SearXNG의 응답을 파싱하지 못합니다.

```powershell
# open-webui → searxng JSON 응답 확인
docker exec open-webui python3 -c "
import urllib.request, json
r = urllib.request.urlopen('http://searxng:8080/search?q=test&format=json')
print('Results:', len(json.loads(r.read()).get('results', [])))
"
```

## 프로젝트 구조

```
local-ai-compose/
├── setup.ps1             # 자동 설치 스크립트 (Windows PowerShell)
├── docker-compose.yml    # 서비스 오케스트레이션
├── .env.example          # 환경변수 템플릿 (커밋됨)
├── .env                  # 실제 환경변수 (gitignore — 직접 작성)
├── .gitignore
├── searxng/
│   └── settings.yml      # SearXNG 커스텀 설정 (JSON 포맷 활성화)
└── data/                 # 영속 데이터 (gitignore — 자동 생성)
    ├── ollama/           # 모델 파일 (모델당 ~4–8GB)
    └── open-webui/       # DB, 채팅 히스토리, RAG 벡터 저장소
```