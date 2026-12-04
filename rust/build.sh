#! /usr/bin/env nix-shell
#! nix-shell -i bash -p gcc

set -e

DEST="$HOME/.config/quickshell"
BINS=("albion-ptm" "albion-qspam" "albion-recorder" "focus-netmon")

echo "=== 1. 开始统一编译四个项目 ==="
cargo build --release --workspace

echo "=== 2. 更新二进制文件到 $DEST ==="
for bin in "${BINS[@]}"; do
    if [ -f "target/release/$bin" ]; then
        rm -f "$DEST/$bin"
        cp "target/release/$bin" "$DEST/$bin"
        echo "✔ 已更新: $DEST/$bin"
    else
        echo "✘ 未找到产物: target/release/$bin"
    fi
done

echo "=== 3. 清理编译缓存 ==="
rm -rf target/
echo "全部完成！目录已恢复几十 KB 极简状态。"

