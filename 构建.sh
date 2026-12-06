#!/usr/bin/env sh
# 构建雅言编译器：由 D 源码生成 构建/雅言。
# 用法：./构建.sh   或   DMD=/path/to/dmd ./构建.sh

set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC_DIR="$ROOT/源"
RUNTIME_C="$ROOT/运行库/雅言运行库.c"
RUNTIME_D="$SRC_DIR/后端/C/运行库.d"
HELPER="$ROOT/工具/生成运行库模块.d"
BUILD_DIR="$ROOT/构建"
OBJ_DIR="$BUILD_DIR/对象"
OUT="$BUILD_DIR/雅言"

mkdir -p "$BUILD_DIR" "$OBJ_DIR" "$(dirname -- "$RUNTIME_D")"

DMD=${DMD:-}
if [ -z "$DMD" ]; then
    DMD=$(command -v dmd || true)
fi
if [ -z "$DMD" ] && [ -f "$HOME/dlang/dmd-2.114.0/activate" ]; then
    . "$HOME/dlang/dmd-2.114.0/activate"
    DMD=$(command -v dmd || true)
fi
if [ -z "$DMD" ]; then
    echo "未找到 dmd。请安装 DMD，或用 DMD=/path/to/dmd 指定。" >&2
    exit 1
fi

echo "使用 D 编译器：$DMD"

# 把 C 运行库嵌入为 D 模块，保证编译器是单个可执行文件。
HELPER_BIN="$OBJ_DIR/生成运行库模块"
"$DMD" "$HELPER" "-of$HELPER_BIN" "-od$OBJ_DIR" -O -release
"$HELPER_BIN" "$RUNTIME_C" "$RUNTIME_D"

SOURCE_LIST="$BUILD_DIR/源文件列表.txt"
find "$SRC_DIR" -name '*.d' -print | sort > "$SOURCE_LIST"
set --
while IFS= read -r SOURCE; do
    set -- "$@" "$SOURCE"
done < "$SOURCE_LIST"
"$DMD" "$@" "-I$SRC_DIR" "-of$OUT" "-od$OBJ_DIR" -O -release

echo "构建完成：$OUT"
