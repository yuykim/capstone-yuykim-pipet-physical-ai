# SETUP — 현재 워크스테이션 환경 셋업 가이드

이 문서는 **현재 SIRLab 워크스테이션**(Ubuntu 24.04 + ROS2 **Jazzy** + RTX PRO 6000) 기준의 최초 1회 셋업 절차다.

> ⚠️ [README.md](README.md)의 셋업 섹션은 옛 노트북 환경(Ubuntu 22.04 + ROS2 **Humble**) 기준이라 이 머신에선 그대로 따라하면 실패한다(`ros-humble-*` 패키지 없음 등). 이 머신에서는 **이 문서(SETUP.md)를 따른다.**

---

## 0. 환경 요약 (이 머신 기준)

| 항목 | 값 |
|------|-----|
| OS | Ubuntu **24.04** (Noble) |
| CPU | AMD Ryzen 7 9800X3D (8코어/16스레드) |
| RAM | 128GB |
| GPU | NVIDIA RTX PRO 6000 Blackwell (VRAM 96GB) |
| ROS2 | **Jazzy** (22.04용 Humble 아님) |
| DDS | Cyclone DDS (`RMW_IMPLEMENTATION=rmw_cyclonedds_cpp`) |
| 레포 경로 | `/home/sirlab/WORKSPACE/capstone-yuykim/capstone-yuykim-pipet-physical-ai` |
| 로봇팔 | Indy7 — 이더넷 192.168.1.10 |
| 로봇손 | Mark7 — USB Serial `/dev/ttyACM*` (현재 `/dev/ttyACM1`) |
| 카메라 | 현재 RealSense D435 오버헤드 1대 (317222074298) |

> **Python 2갈래 구조 (중요)**
> - **ROS2 런타임 / 추론 노드** → 시스템 Python **3.12** (`/usr/bin/python3`). ROS2 Jazzy가 쓰는 버전.
> - **AI 학습 / 데이터 변환** → conda `lerobot` 환경 Python **3.12** (`torch 2.10+cu128`, `lerobot 0.5.1`).
> - base conda(Python 3.13)에는 ROS/neuromeka를 깔지 않는다(grpcio 빌드 실패함).

---

## 1. ROS2 Jazzy 설치

```bash
# apt 저장소 등록
sudo apt install -y software-properties-common curl
sudo curl -sSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.key \
  -o /usr/share/keyrings/ros-archive-keyring.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/ros-archive-keyring.gpg] \
http://packages.ros.org/ros2/ubuntu $(. /etc/os-release && echo $UBUNTU_CODENAME) main" \
  | sudo tee /etc/apt/sources.list.d/ros2.list > /dev/null
sudo apt update

# 데스크톱 + 프로젝트 의존 패키지 (전부 jazzy)
sudo apt install -y \
  ros-jazzy-desktop \
  ros-jazzy-rmw-cyclonedds-cpp \
  ros-jazzy-ros2-control ros-jazzy-ros2-controllers \
  ros-jazzy-cv-bridge ros-jazzy-image-transport \
  ros-jazzy-realsense2-camera \
  ros-jazzy-pinocchio \
  python3-pygame \
  python3-colcon-common-extensions

# 확인
source /opt/ros/jazzy/setup.bash
ros2 --version   # jazzy
```

> `ros-jazzy-pinocchio`는 추론 시 EE pose FK(`pinocchio`)에 쓴다. `indy_moveit` / `indy_gazebo`는 이 프로젝트에서 미사용이라 MoveIt 패키지는 설치하지 않는다(빌드 시 제외).

---

## 2. 시스템 Python(3.12)에 ROS/로봇 의존성

ROS2 노드(데이터 수집·추론)는 시스템 Python을 쓰므로 여기에 설치한다. Ubuntu 24.04는 PEP668로 시스템 pip 설치를 막으므로 `--break-system-packages`를 쓴다.

```bash
sudo apt install -y python3-pip python3-dev

# ⚠️ conda가 활성화돼 있으면 먼저 끈다 (pip3가 conda python으로 새는 것 방지)
conda deactivate 2>/dev/null || true

/usr/bin/python3 -m pip install --break-system-packages \
  neuromeka numpy opencv-python pyzmq

# 확인 (시스템 python3.12)
/usr/bin/python3 -c "import neuromeka; print('neuromeka OK')"
/usr/bin/python3 -c "import pinocchio; print('pinocchio OK')"   # apt로 설치된 것
```

> base conda(Python 3.13)에서 `pip install neuromeka`를 하면 `grpcio==1.59.0` 빌드가 `pkg_resources` 없음으로 **실패**한다. 반드시 `/usr/bin/python3`(3.12)로 설치할 것.

---

## 3. AI 학습용 conda 환경 (`lerobot`)

```bash
# (최초 1회) Anaconda TOS 미동의 시
conda tos accept --override-channels --channel https://repo.anaconda.com/pkgs/main
conda tos accept --override-channels --channel https://repo.anaconda.com/pkgs/r

conda create -n lerobot python=3.12 -y
conda activate lerobot

cd /home/sirlab/WORKSPACE/capstone-yuykim/capstone-yuykim-pipet-physical-ai

# vendored LeRobot 설치 (torch 2.10+cu128 등 의존성 자동 설치)
pip install -e ai/lerobot_source/lerobot

# FK(ee_pose) + 추론 사이드카
pip install pin pyzmq

# 확인
python -c "import torch, lerobot; print('torch', torch.__version__, '| lerobot', lerobot.__version__, '| cuda', torch.cuda.is_available())"
# torch 2.10.0+cu128 | lerobot 0.5.1 | cuda True
```

> Blackwell GPU(sm_120)는 `torch 2.10+cu128`에서 정상 동작한다(bf16 AMP 확인됨). 별도 torch를 먼저 깔 필요 없이 `pip install -e`가 알아서 끌어온다.

---

## 4. 서브모듈 (Indy7 드라이버)

`ros2_ws/src/indy7_ros2`(neuromeka-robotics/indy-ros2)는 기존 핀 커밋이 업스트림에서 사라져 `git submodule update`가 실패할 수 있다. 그 경우 브랜치를 직접 클론한다.

```bash
cd /home/sirlab/WORKSPACE/capstone-yuykim/capstone-yuykim-pipet-physical-ai

# 정상 경로
git submodule update --init --recursive

# 위가 'not our ref' 로 실패하면:
rm -rf ros2_ws/src/indy7_ros2
git clone --depth 1 https://github.com/neuromeka-robotics/indy-ros2.git \
  ros2_ws/src/indy7_ros2
# 기본 브랜치 humble-indyDCP3 가 받아진다.
# 주의: 이 저장소에는 Xbox teleop topic bridge 로컬 패치가 필요하므로
# 직접 클론 후에는 상위 저장소가 기록한 서브모듈 커밋을 복구해야 한다.
```

---

## 5. ROS2 워크스페이스 빌드

```bash
cd /home/sirlab/WORKSPACE/capstone-yuykim/capstone-yuykim-pipet-physical-ai/ros2_ws
source /opt/ros/jazzy/setup.bash
export RMW_IMPLEMENTATION=rmw_cyclonedds_cpp

# 미사용 패키지(indy_moveit, indy_gazebo) 제외하고 빌드
colcon build --symlink-install --packages-ignore indy_moveit indy_gazebo

source install/setup.bash
```

- 결과: **12개 패키지 빌드 성공**.
- `pipet_hand_mark7_driver`에서 Jazzy API deprecation 경고(`on_init`)가 뜨지만 동작에는 영향 없다.
- 빌드 충돌 시: `rm -rf build install log` 후 재빌드.

---

## 6. 네트워크 (PC ↔ Indy7)

USB 이더넷 동글을 바꾸면 인터페이스 이름(`enx...`)이 바뀐다. 실제 이름을 확인 후 고정 IP를 잡는다.

> 이 머신의 현재 로봇용 동글 이름은 **`enx00e04cae0a69`**다(옛 문서의 `enx00e04c360046`이 아님). 동글을 또 바꾸면 달라지니 항상 `ip -br link`로 먼저 확인할 것.

```bash
# 0. 실제 USB 이더넷 인터페이스 이름 + 케이블 상태 확인
ip -br link | grep enx        # 현재: enx00e04cae0a69 (UP = 케이블 연결됨)

# 1. (있으면) 멈춰있는 자동 프로필 정리
sudo nmcli con delete "Wired connection 3" 2>/dev/null || true

# 2. 실제 이름으로 고정 IP 프로필 생성 (<INDY_IF> = 위에서 확인한 이름)
sudo nmcli con add type ethernet ifname enx00e04cae0a69 con-name indy7-static \
  ipv4.addresses 192.168.1.100/24 ipv4.method manual ipv6.method ignore autoconnect yes

# 3. 활성화
sudo nmcli con up indy7-static

# 4. 확인
ip addr show enx00e04cae0a69 | grep inet    # inet 192.168.1.100/24 보여야 함
ping -c 2 192.168.1.10                       # 응답 와야 함 (0% packet loss)
nc -zv 192.168.1.10 20001                    # gRPC 포트 OK
```

- `autoconnect yes`라 한 번 만들면 다음 부팅 때도 자동 연결된다.
- 인터넷용 인터페이스(`enp10s0`, 학교망)와 별개이므로 둘이 동시에 떠 있어도 무방하다.

> 이미 `indy7-static` 프로필이 옛 인터페이스 이름으로 남아 있으면 `nmcli con mod indy7-static connection.interface-name <INDY_IF>`로 갱신하거나, 중복 프로필을 정리한다. (자세한 내역은 [history.md](history.md) 26.04.10 항목)

---

## 7. 셸 환경 (실행할 때마다)

### ROS2 (데이터 수집 / 추론)

```bash
cd /home/sirlab/WORKSPACE/capstone-yuykim/capstone-yuykim-pipet-physical-ai
source /opt/ros/jazzy/setup.bash
source ros2_ws/install/setup.bash
export RMW_IMPLEMENTATION=rmw_cyclonedds_cpp
# 또는: source run_scripts/00_env_ros.sh
```

`00_env_ros.sh`는 Conda base가 활성화되어 있어도 Jazzy와 호환되는
`/usr/bin/python3`(3.12)를 우선하도록 `PATH`를 정리한다.

현재 사용자 셸에는 다음 실행 alias를 사용한다.

```bash
control_backend  # Indy7 + Mark7 + overhead camera + collector
control          # Xbox controller teleop
```

alias 설정을 변경한 직후 현재 터미널에 반영하려면 `source ~/.bash_aliases`를
실행한다. backend는 Mark7 권한을 위해 내부적으로 `sg dialout` 세션에서
실행된다.

### Mark7 권한 및 현재 장치 확인

```bash
ls -l /dev/ttyACM*
sudo usermod -aG dialout "$USER"
```

그룹 변경은 로그아웃/로그인 후 적용된다. 그 전에는 backend를
`sg dialout -c 'bash -lc "..."'` 형태로 실행한다. `/dev/ttyACM` 번호는 USB
재연결 후 달라질 수 있으므로 launch의 `mark7_port`에 현재 경로를 넘긴다.

### Xbox 컨트롤러 권한 및 확인

Ubuntu 24.04에서는 Xbox/호환 패드가 `/dev/input/event*`로 잡히며 일반
사용자는 `input` 그룹 권한이 필요할 수 있다.

```bash
sudo usermod -aG input "$USER"
# 그룹 변경은 로그아웃 후 다시 로그인해야 적용된다.

ls -l /dev/input/by-id/*event-joystick
source run_scripts/00_env_ros.sh
ros2 run pipet_system_teleop xbox_servo_node --ros-args -p debug_input:=true
```

노드는 `/dev/input/by-id/*event-joystick`를 자동 탐색하고 커널이 보고하는
축 범위를 사용한다. 자동 탐색이 안 되면 실제 event 경로를 지정한다.

```bash
ros2 run pipet_system_teleop xbox_servo_node --ros-args \
  -p event_device:=/dev/input/eventN -p debug_input:=true
```

### AI 학습 / 변환 (conda lerobot)

```bash
cd /home/sirlab/WORKSPACE/capstone-yuykim/capstone-yuykim-pipet-physical-ai
source /home/sirlab/miniconda3/etc/profile.d/conda.sh
conda activate lerobot
export PYTHONPATH="$PWD/ai/lerobot_source/lerobot/src:$PWD/ai/data_conversion/npz_to_lerobot:${PYTHONPATH:-}"
export HF_HOME="$PWD/ai/.cache/huggingface"
export HF_DATASETS_CACHE="$HF_HOME/datasets"
export PYTORCH_ALLOC_CONF=expandable_segments:True
```

> `run_scripts/2x_*.sh` 학습 스크립트는 위 환경 설정을 내부에서 자동으로 한다(프롬프트에 `(lerobot)`이 떠야 정상).

---

## 8. 설치 검증 (한 번에 확인)

```bash
echo "[ROS2]"   && ls /opt/ros/                                   # jazzy
echo "[빌드]"   && ls ros2_ws/install >/dev/null && echo OK       # colcon 결과
echo "[neuromeka]" && /usr/bin/python3 -c "import neuromeka; print('OK')"
echo "[pinocchio]" && /usr/bin/python3 -c "import pinocchio; print('OK')"
echo "[lerobot]" && /home/sirlab/miniconda3/envs/lerobot/bin/python \
  -c "import torch,lerobot; print('torch',torch.__version__,'lerobot',lerobot.__version__,'cuda',torch.cuda.is_available())"
```

기대 출력:
```
[ROS2]      jazzy
[빌드]      OK
[neuromeka] OK
[pinocchio] OK
[lerobot]   torch 2.10.0+cu128 lerobot 0.5.1 cuda True
```

---

## 9. 학습 빠른 시작 (참고)

데이터 변환 + 학습은 `run_scripts/`로 한다. overhead 단독 + depth 비교 학습 예:

```bash
# depth 포함 (RAM 캐시로 디코딩 병목 제거: LEROBOT_RAM_CACHE=1)
STAGE=depth   ./run_scripts/25_train_overhead_fast.sh
# depth 제외
STAGE=nodepth ./run_scripts/25_train_overhead_fast.sh
```

- 학습 하이퍼파라미터·결과·병목 해결 상세는 [history.md](history.md) 26.06.06 항목 참고.
- 일반 학습/추론 흐름은 [README.md](README.md) 6~7장 참고(명령은 동일, 단 환경만 위 Jazzy/conda 기준).

---

## 10. 자주 막히는 곳

| 증상 | 원인 / 해결 |
|------|-------------|
| `E: Unable to locate package ros-humble-*` | 이 머신은 Jazzy. `ros-jazzy-*`로 설치 (이 문서 1장) |
| `cd <repo_root>` syntax error | `<repo_root>`는 플레이스홀더. 실제 경로로 바꿔 입력 |
| `pip neuromeka → grpcio 빌드 실패 (pkg_resources)` | base conda(py3.13)로 깔린 것. `/usr/bin/python3`(3.12)로 설치 |
| `externally-managed-environment` | Ubuntu 24.04 PEP668. 시스템 pip는 `--break-system-packages` |
| `colcon: CMake ... moveit_msgs` | `--packages-ignore indy_moveit indy_gazebo`로 빌드 |
| `exec: python: not found` (학습 스크립트) | conda `lerobot` 미활성. 7장 환경 설정 먼저 |
| `git submodule ... not our ref` | indy7_ros2 직접 클론 (이 문서 4장) |
| `ModuleNotFoundError: pygame` | `sudo apt install python3-pygame` 후 `/usr/bin/python3 -c "import pygame"` 확인 |
| 컨트롤러 `Permission denied` | 사용자를 `input` 그룹에 추가하고 로그아웃/로그인 |
| 컨트롤러 장치를 못 찾음 | 연결 후 `/dev/input/by-id/*event-joystick` 확인, 필요하면 `event_device` 직접 지정 |
