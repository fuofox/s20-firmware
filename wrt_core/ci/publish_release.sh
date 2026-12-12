#!/usr/bin/env bash
# 把一次构建的产物发布到「品牌型号-YYYYMMDD」日聚合 Release。
# 同一天、同一品牌型号的多套配置（如 Open/Closed）会并发调用本脚本，
# 因此需要容忍 create 冲突，并且只写静态 body，避免相互覆盖。
set -euo pipefail

tag=${1:?usage: publish_release.sh <tag> <body_file> <files_dir>}
body=${2:?usage: publish_release.sh <tag> <body_file> <files_dir>}
files_dir=${3:?usage: publish_release.sh <tag> <body_file> <files_dir>}

export GH_TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
if [[ -z ${GH_REPO:-} && -n ${GITHUB_REPOSITORY:-} ]]; then
    export GH_REPO="$GITHUB_REPOSITORY"
fi
if [[ -z $GH_TOKEN ]]; then
    echo "错误：缺少 GH_TOKEN / GITHUB_TOKEN" >&2
    exit 1
fi
if [[ ! -f $body ]]; then
    echo "错误：Release 说明文件不存在：$body" >&2
    exit 1
fi
if [[ ! -d $files_dir ]]; then
    echo "错误：待发布目录不存在：$files_dir" >&2
    exit 1
fi

release_exists() {
    gh release view "$tag" --json tagName >/dev/null 2>&1
}

create_args=(--title "$tag" --notes-file "$body")
if [[ -n ${GITHUB_SHA:-} ]]; then
    create_args+=(--target "$GITHUB_SHA")
fi

for attempt in 1 2 3 4 5; do
    if release_exists; then
        break
    fi
    if gh release create "$tag" "${create_args[@]}" >/dev/null 2>&1; then
        break
    fi
    # 另一个机型的构建可能刚刚创建了同一个 tag，视为成功。
    if release_exists; then
        break
    fi
    echo "等待日聚合 Release $tag 就绪（第 $attempt 次）..." >&2
    sleep 3
done
if ! release_exists; then
    echo "错误：无法创建或找到 Release $tag" >&2
    exit 1
fi

# body 是静态说明（不含插件列表、单次构建的源码/内核等易变信息），
# 多个并发 run 写入同一内容不会互相污染。
gh release edit "$tag" --notes-file "$body"

mapfile -d '' files < <(find "$files_dir" -maxdepth 1 -type f -print0 | sort -z)
if (( ${#files[@]} == 0 )); then
    echo "错误：$files_dir 中没有可上传的文件" >&2
    exit 1
fi
printf '发布到 %s 的文件：\n' "$tag"
printf '  %s\n' "${files[@]}"
gh release upload "$tag" "${files[@]}" --clobber
echo "已发布 ${#files[@]} 个文件到 $tag。"
