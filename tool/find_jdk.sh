#!/bin/sh
# Prints the home of a JDK that Gradle 8.12 can run on (Java 17–21).
#   sh tool/find_jdk.sh            search the usual places, print the first match
#   sh tool/find_jdk.sh --install  same, else download Eclipse Temurin 21 into a
#                                  per-user cache (checksum verified) and print it
#   sh tool/find_jdk.sh DIR        exit 0 only if DIR is such a JDK
# NEO_JDK=/path/to/jdk picks one explicitly; NEO_JDK_CACHE moves the cache
# (default ~/.cache/neo-authenticator).

major() {
  sed -n 's/^JAVA_VERSION="\([0-9]*\).*/\1/p' "$1/release" 2>/dev/null
}

usable() {
  [ -n "$1" ] && [ -x "$1/bin/java" ] || return 1
  v=$(major "$1")
  [ -n "$v" ] && [ "$v" -ge 17 ] && [ "$v" -le 21 ]
}

cache="${NEO_JDK_CACHE:-$HOME/.cache/neo-authenticator}/temurin-21"

candidates() {
  echo "$NEO_JDK"
  echo "$JAVA_HOME"
  for v in 21 17; do
    [ -x /usr/libexec/java_home ] && /usr/libexec/java_home -v "$v" 2>/dev/null
    for prefix in /opt/homebrew /usr/local; do
      echo "$prefix/opt/openjdk@$v/libexec/openjdk.jdk/Contents/Home"
    done
  done
  echo "/Applications/Android Studio.app/Contents/jbr/Contents/Home"
  echo "$HOME/Applications/Android Studio.app/Contents/jbr/Contents/Home"
  for dir in "$cache"/*/Contents/Home "$cache"/* \
    /Library/Java/JavaVirtualMachines/*/Contents/Home "$HOME"/Library/Java/JavaVirtualMachines/*/Contents/Home \
    "$HOME"/.sdkman/candidates/java/* /usr/lib/jvm/* /opt/android-studio/jbr "$HOME"/android-studio/jbr; do
    echo "$dir"
  done
}

search() {
  candidates | while IFS= read -r dir; do
    if usable "$dir"; then
      echo "$dir"
      exit 3
    fi
  done
  [ $? -eq 3 ]
}

install() {
  case "$(uname -s)" in Darwin) os=mac ;; Linux) os=linux ;; *) return 1 ;; esac
  case "$(uname -m)" in arm64 | aarch64) arch=aarch64 ;; x86_64 | amd64) arch=x64 ;; *) return 1 ;; esac
  command -v curl >/dev/null && command -v python3 >/dev/null || return 1

  api="https://api.adoptium.net/v3/assets/latest/21/hotspot?architecture=$arch&image_type=jdk&os=$os&vendor=eclipse"
  meta=$(curl -fsSL "$api" | python3 -c 'import json, sys
p = json.load(sys.stdin)[0]["binary"]["package"]
print(p["link"], p["checksum"])') || return 1
  link=${meta% *}
  sum=${meta#* }
  case "$link" in https://*.tar.gz) ;; *) return 1 ;; esac

  echo "Tải Eclipse Temurin JDK 21 cho Gradle → $cache" >&2
  tmp=$(mktemp -d) || return 1
  if command -v shasum >/dev/null; then check="shasum -a 256 -c -"; else check="sha256sum -c -"; fi
  if curl -fL --progress-bar -o "$tmp/jdk.tar.gz" "$link" &&
    echo "$sum  $tmp/jdk.tar.gz" | $check >/dev/null &&
    mkdir -p "$tmp/x" && tar -xzf "$tmp/jdk.tar.gz" -C "$tmp/x"; then
    mkdir -p "$(dirname "$cache")" && rm -rf "$cache" && mv "$tmp/x" "$cache"
    rm -rf "$tmp"
    search
  else
    echo "Tải hoặc kiểm tra JDK không thành công." >&2
    rm -rf "$tmp"
    return 1
  fi
}

case "$1" in
  --install) search || install ;;
  "") search ;;
  *) usable "$1" ;;
esac
