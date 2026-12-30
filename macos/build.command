#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$PATH:/usr/local/bin"
mkdir -p logs work deps screenshots
exec > >(tee logs/build.log) 2>&1
lock="$PWD/work/.building"
if ! mkdir "$lock" 2>/dev/null; then echo "工作目录正在构建，锁目录 $lock"; exit 1; fi
trap 'rmdir "$lock"' EXIT
trap 'echo "构建失败，行号 ${LINENO}。请查看 $PWD/logs 中对应步骤的日志。"' ERR
[[ $(uname -s) == Darwin ]] || { echo "此构建脚本只面向 macOS"; exit 1; }
arch=$(uname -m)
[[ "$arch" == arm64 || "$arch" == x86_64 ]] || { echo "不支持的 Mac 架构：$arch"; exit 1; }
[[ $(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0) == 0 ]] || { echo "请使用原生终端构建，不要通过 Rosetta 翻译环境构建"; exit 1; }
export LENO_MAC_ARCH="$arch"
echo "正在为 $(sysctl -n machdep.cpu.brand_string)（${LENO_MAC_ARCH}）构建 LenoMusic"
sw_vers
xcode-select -p
xcrun --show-sdk-path
xcrun clang --version
for tool in git python3 codesign install_name_tool; do command -v "$tool"; done
export MACOSX_DEPLOYMENT_TARGET=15.0
python3 -c 'import sys; sys.exit("需要 Python 3.9 或更新版本") if sys.version_info < (3,9) else None'
echo "[1/6] 核对源码版本、恢复音频源码"
bash scripts/sources.sh
if ! deps/venv/bin/cmake --version >/dev/null 2>&1 || ! deps/venv/bin/ninja --version >/dev/null 2>&1; then
    python3 -m venv deps/venv
    deps/venv/bin/python -m pip install --disable-pip-version-check cmake==3.31.6 ninja==1.13.2
fi
deps/venv/bin/cmake --version
deps/venv/bin/ninja --version
echo "[2/6] 生成工作副本，编译 LenoLang 及原生运行时"
python3 scripts/prepare.py
python3 scripts/icons.py
python3 scripts/compiler.py >logs/toolchain.log 2>&1
work/build/leno -v
echo "[3/6] 编译 SDL、字体和原生库"
bash scripts/sdl.sh >logs/sdl.log 2>&1
bash scripts/native.sh >logs/bridges.log 2>&1
bash scripts/stage-libs.sh
echo "[4/6] 编译 GUI 并核对字节码格式"
(cd work/app && ../build/leno --no-cache -c musicdl_gui.leno && ../build/leno_vm --check-bin musicdl_gui.lenb) >logs/compile-gui.log 2>&1
echo "[5/6] 组装应用，检查依赖并执行本机签名"
bash scripts/bundle.sh >logs/bundle.log 2>&1
echo "[6/6] 启动应用并验证首屏"
python3 tests/launch.py
test -s work/package/LenoMusic.app/Contents/Resources/musicdl_gui.lenb
backup="work/previous-$(date +%Y%m%d-%H%M%S)"
if [[ -e LenoMusic.app ]]; then
    mkdir -p "$backup"
    mv LenoMusic.app "$backup/"
fi
if ! mv work/package/LenoMusic.app ./; then
    if [[ -d "$backup/LenoMusic.app" ]]; then mv "$backup/LenoMusic.app" ./; fi
    exit 1
fi
codesign --verify --deep --strict --verbose=1 LenoMusic.app
echo "构建完成 $PWD/LenoMusic.app"
