
# local-ai-compose — 자동 설치 스크립트 (Windows PowerShell)
# 사용법: PowerShell 터미널에서 프로젝트 루트에서 실행
#   PowerShell: .\setup.ps1
#
# 수행 작업:
#   1. 사전 요구사항 확인 (Docker, NVIDIA GPU)
#   2. .env 파일 생성 및 시크릿 키 자동 생성
#   3. 컨테이너 기동 및 헬스체크 대기
#   4. Ollama 모델 다운로드 (llama3.1:8b, nomic-embed-text)
#   5. 브라우저 자동 오픈 및 다음 단계 안내

$ErrorActionPreference = "Stop"

# ── 색상 출력 헬퍼 ───────────────────────────────────────────
function Write-Step   { param($msg) Write-Host "`n▶ $msg" -ForegroundColor Cyan }
function Write-OK     { param($msg) Write-Host "  ✓ $msg" -ForegroundColor Green }
function Write-Warn   { param($msg) Write-Host "  ⚠ $msg" -ForegroundColor Yellow }
function Write-Fail   { param($msg) Write-Host "  ✗ $msg" -ForegroundColor Red ; exit 1 }
function Write-Info   { param($msg) Write-Host "    $msg" -ForegroundColor Gray }

# ── 배너 ────────────────────────────────────────────────────
Write-Host ""
Write-Host "╔══════════════════════════════════════════════╗" -ForegroundColor Magenta
Write-Host "║        local-ai-compose  Setup Script        ║" -ForegroundColor Magenta
Write-Host "║   Ollama + Open WebUI + SearXNG on Docker    ║" -ForegroundColor Magenta
Write-Host "╚══════════════════════════════════════════════╝" -ForegroundColor Magenta
Write-Host ""


# ════════════════════════════════════════════════════════════
# STEP 1: 사전 요구사항 확인
# ════════════════════════════════════════════════════════════
Write-Step "사전 요구사항 확인"

# Docker 확인
try {
    $dockerVer = docker version --format "{{.Client.Version}}" 2>&1
    if ($LASTEXITCODE -ne 0) { throw }
    Write-OK "Docker $dockerVer"
} catch {
    Write-Fail "Docker가 설치되어 있지 않거나 실행 중이 아닙니다.`n    Docker Desktop을 설치하고 WSL2 백엔드를 활성화하세요:`n    https://www.docker.com/products/docker-desktop/"
}

# Docker Compose 확인
try {
    $composeVer = docker compose version --short 2>&1
    if ($LASTEXITCODE -ne 0) { throw }
    Write-OK "Docker Compose $composeVer"
} catch {
    Write-Fail "Docker Compose를 사용할 수 없습니다. Docker Desktop을 최신 버전으로 업데이트하세요."
}

# NVIDIA GPU 확인
try {
    $gpuInfo = nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader 2>&1
    if ($LASTEXITCODE -ne 0) { throw }
    Write-OK "NVIDIA GPU: $gpuInfo"
} catch {
    Write-Warn "NVIDIA GPU를 감지하지 못했습니다."
    Write-Info "GPU 없이도 CPU 모드로 실행 가능하지만 추론 속도가 매우 느립니다."
    Write-Info "NVIDIA Container Toolkit 설치 확인: https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/"
    $continue = Read-Host "    계속 진행하시겠습니까? (y/N)"
    if ($continue -ne 'y' -and $continue -ne 'Y') { exit 0 }
}


# ════════════════════════════════════════════════════════════
# STEP 2: .env 파일 생성
# ════════════════════════════════════════════════════════════
Write-Step ".env 파일 설정"

if (Test-Path ".env") {
    Write-Warn ".env 파일이 이미 존재합니다. 덮어쓰지 않고 건너뜁니다."
    Write-Info "새로 생성하려면 .env 파일을 삭제한 후 스크립트를 다시 실행하세요."
} else {
    if (-not (Test-Path ".env.example")) {
        Write-Fail ".env.example 파일을 찾을 수 없습니다. 프로젝트 루트에서 실행하고 있는지 확인하세요."
    }

    # 시크릿 키 생성 (64자리 hex)
    $webuiKey    = -join ((1..32) | ForEach-Object { '{0:x2}' -f (Get-Random -Maximum 256) })
    $searxngKey  = -join ((1..32) | ForEach-Object { '{0:x2}' -f (Get-Random -Maximum 256) })

    (Get-Content ".env.example") `
        -replace '^WEBUI_SECRET_KEY=$',  "WEBUI_SECRET_KEY=$webuiKey" `
        -replace '^SEARXNG_SECRET=$',    "SEARXNG_SECRET=$searxngKey" |
        Set-Content ".env" -Encoding UTF8

    Write-OK ".env 생성 완료 (시크릿 키 자동 생성됨)"
    Write-Info "Claude/OpenAI API를 사용하려면 .env의 OPENAI_API_BASE_URL / OPENAI_API_KEY를 채우세요."
}


# ════════════════════════════════════════════════════════════
# STEP 3: 컨테이너 기동
# ════════════════════════════════════════════════════════════
Write-Step "컨테이너 기동 (최초 실행 시 이미지 다운로드로 수 분 소요)"

docker compose up -d
if ($LASTEXITCODE -ne 0) {
    Write-Fail "docker compose up 실패. 로그 확인: docker compose logs"
}
Write-OK "컨테이너 기동 명령 실행 완료"

# Open WebUI 헬스체크 대기 (최대 120초)
Write-Info "Open WebUI 초기화 대기 중..."
$timeout = 120
$elapsed = 0
$healthy = $false
while ($elapsed -lt $timeout) {
    $status = docker inspect --format='{{.State.Health.Status}}' open-webui 2>$null
    if ($status -eq "healthy") {
        $healthy = $true
        break
    }
    Start-Sleep -Seconds 3
    $elapsed += 3
    Write-Host "." -NoNewline
}
Write-Host ""

if ($healthy) {
    Write-OK "Open WebUI 정상 기동 (healthy)"
} else {
    Write-Warn "헬스체크 시간 초과. 컨테이너가 아직 초기화 중일 수 있습니다."
    Write-Info "상태 확인: docker compose ps"
    Write-Info "로그 확인: docker compose logs -f open-webui"
}


# ════════════════════════════════════════════════════════════
# STEP 4: Ollama 모델 다운로드
# ════════════════════════════════════════════════════════════
Write-Step "Ollama 모델 다운로드"

$installedModels = docker exec ollama ollama list 2>&1

# nomic-embed-text (RAG 임베딩, 274MB)
if ($installedModels -match "nomic-embed-text") {
    Write-OK "nomic-embed-text 이미 설치됨 (건너뜀)"
} else {
    Write-Info "nomic-embed-text 다운로드 중... (274MB, RAG 임베딩용)"
    docker exec ollama ollama pull nomic-embed-text
    if ($LASTEXITCODE -eq 0) {
        Write-OK "nomic-embed-text 설치 완료"
    } else {
        Write-Warn "nomic-embed-text 다운로드 실패. 나중에 수동으로 실행하세요:"
        Write-Info "docker exec -it ollama ollama pull nomic-embed-text"
    }
}

# llama3.1:8b (메인 LLM, ~4.9GB)
if ($installedModels -match "llama3.1:8b") {
    Write-OK "llama3.1:8b 이미 설치됨 (건너뜀)"
} else {
    Write-Info "llama3.1:8b 다운로드 중... (4.9GB, 네트워크 속도에 따라 수 분~수십 분 소요)"
    docker exec ollama ollama pull llama3.1:8b
    if ($LASTEXITCODE -eq 0) {
        Write-OK "llama3.1:8b 설치 완료"
    } else {
        Write-Warn "llama3.1:8b 다운로드 실패. 나중에 수동으로 실행하세요:"
        Write-Info "docker exec -it ollama ollama pull llama3.1:8b"
    }
}


# ════════════════════════════════════════════════════════════
# STEP 5: 완료 안내
# ════════════════════════════════════════════════════════════
Write-Host ""
Write-Host "╔══════════════════════════════════════════════╗" -ForegroundColor Green
Write-Host "║              설치 완료!                      ║" -ForegroundColor Green
Write-Host "╚══════════════════════════════════════════════╝" -ForegroundColor Green
Write-Host ""
Write-Host "  접속 주소: http://localhost:3000" -ForegroundColor White
Write-Host ""
Write-Host "  [다음 단계]" -ForegroundColor Cyan
Write-Host "  1. 브라우저에서 http://localhost:3000 접속" -ForegroundColor White
Write-Host "  2. 처음 가입하는 계정이 자동으로 관리자(Admin)가 됩니다" -ForegroundColor White
Write-Host "     ※ 가입 후 반드시 .env의 ENABLE_SIGNUP=false를 확인하세요" -ForegroundColor Yellow
Write-Host "  3. RAG 설정: Admin Panel → Settings → Documents" -ForegroundColor White
Write-Host "       → Embedding Model: nomic-embed-text" -ForegroundColor Gray
Write-Host "  4. 채팅창 하단 도구 → Web Search 토글 ON" -ForegroundColor White
Write-Host ""
Write-Host "  [서비스 포트]" -ForegroundColor Cyan
Write-Host "  Open WebUI  → http://localhost:3000  (메인)" -ForegroundColor White
Write-Host "  Ollama API  → http://localhost:11434 (디버그)" -ForegroundColor White
Write-Host "  SearXNG     → http://localhost:8888  (관리)" -ForegroundColor White
Write-Host ""

Start-Process 'http://localhost:3000'
