#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p src native/history
checkout_source() {
    local path="$1" repo="$2" revision="$3"
    if [[ ! -d "$path/.git" ]]; then
        git clone --filter=blob:none --no-checkout "https://github.com/$repo.git" "$path"
        if [[ "$repo" == jarodHAN/* ]]; then
            git -C "$path" sparse-checkout set --cone LenoLang native-src
        fi
        git -C "$path" checkout --detach "$revision"
    fi
    if [[ "$(git -C "$path" rev-parse HEAD)" != "$revision" ]]; then
        echo "$path 版本与锁定提交不一致。已保留当前仓库。"
        exit 1
    fi
    echo "$repo $revision"
}
checkout_source src/LenoLang cheng8214/LenoLang c0ca98bb882eb35df530b5a099817b326e583b92
checkout_source src/port-reference jarodHAN/LenoMusic-macos 9105624dda75e26acd49d78bc677de1e75980a15
history=44d187c1bbd206b84d79faa03f3e455ff48dd249
for file in miniaudio.h miniaudio_dll.c stb_vorbis.c; do
    blob="$history:build/leno_module/LenoMusic/src/$file"
    expected=$(git -C src/LenoLang rev-parse "$blob")
    dest="native/history/$file"
    if [[ ! -e "$dest" ]]; then
        git -C src/LenoLang show "$blob" >"$dest.new"
        mv "$dest.new" "$dest"
    fi
    [[ $(git hash-object "$dest") == "$expected" ]] || { echo "历史源码校验失败 $file"; exit 1; }
    echo "$file $expected"
done
