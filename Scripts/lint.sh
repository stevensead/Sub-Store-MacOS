#!/bin/sh

# 使用 Xcode 自带的 swift-format，避免为基础代码规范引入第三方依赖。
set -eu

cd "$(dirname "$0")/.."
xcrun swift-format lint --recursive --strict \
  SubStoreMac \
  SubStoreMacTests
