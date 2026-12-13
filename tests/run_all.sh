#!/usr/bin/env bash
# 一键校验：导入 → 主场景无界面跑 300 帧（查脚本错误）→ 冒烟测试。
# 用法：GODOT=/path/to/godot tests/run_all.sh
# 默认找 /workspace/tools/godot/Godot_v4.3-stable_linux.x86_64，再找 PATH 里的 godot。
cd "$(dirname "$0")/.."
G="$GODOT"
if [ -z "$G" ] && [ -x /workspace/tools/godot/Godot_v4.3-stable_linux.x86_64 ]; then G=/workspace/tools/godot/Godot_v4.3-stable_linux.x86_64; fi
if [ -z "$G" ]; then G=godot; fi
fail=0
echo "== import"
"$G" --headless --path . --import >/tmp/escape_import.log 2>&1
if grep -E "SCRIPT ERROR|Parse Error|Compile Error" /tmp/escape_import.log; then fail=1; fi
echo "== main scene 300 frames"
"$G" --headless --path . --quit-after 300 >/tmp/escape_main.log 2>&1
if grep -E "SCRIPT ERROR|Parse Error|Compile Error" /tmp/escape_main.log; then fail=1; fi
echo "== smoke tests"
"$G" --headless --path . -s res://tests/run_tests.gd || fail=1
echo "== key focus test (space/enter after clicking a button)"
"$G" --headless --path . -s res://tests/key_focus_test.gd || fail=1
echo "== ui text check (needs a window: xvfb)"
if command -v xvfb-run >/dev/null 2>&1; then
  xvfb-run -a -s "-screen 0 1280x720x24" "$G" --path . --rendering-driver opengl3 -s res://tests/check_ui_text.gd >/tmp/escape_ui.log 2>&1 || fail=1
  grep -E "ui text check|UI TEXT|FAIL|SCRIPT ERROR" /tmp/escape_ui.log
else
  "$G" --path . --rendering-driver opengl3 -s res://tests/check_ui_text.gd >/tmp/escape_ui.log 2>&1 || fail=1
  grep -E "ui text check|UI TEXT|FAIL|SCRIPT ERROR" /tmp/escape_ui.log
fi
if [ $fail -eq 0 ]; then echo "RUN_ALL OK"; else echo "RUN_ALL FAILED"; fi
exit $fail
