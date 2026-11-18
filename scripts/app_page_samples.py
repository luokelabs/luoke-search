"""Records what the search app page reads and what its taps answer (search#122), with luoke-agent's own MCP
client (scripts/agent/mcp.py), into a Markdown file of samples.

Against a development `serve` over synthetic files only, its folders under `--root` (written as `~/样例` in the
samples, so no local path goes in):

    cp -R testbed/zh .dev/p122-files
    .build/debug/luoke-search settings --add-folder "$PWD/.dev/p122-files/office" --index .dev/p122
    .build/debug/luoke-search index "$PWD/.dev/p122-files/office" --index .dev/p122
    LUOKE_SEARCH_OPENER=dry .build/debug/luoke-search serve --index .dev/p122 --socket /tmp/ls122.sock &
    python3 -I scripts/app_page_samples.py --socket /tmp/ls122.sock --root "$PWD/.dev/p122-files" --out docs/应用页样例.md
"""

import argparse
import json
import os
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "agent"))
import mcp  # noqa: E402

TAP = {"surfaceId": "search-app", "componentId": "b1", "at": "2026-11-13T10:00:00+09:00"}
HIT_FIELDS = ["title", "kind_label", "reason", "snippet", "ranges", "title_ranges", "relevance", "why"]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--socket", required=True)
    parser.add_argument("--root", required=True, help="the synthetic files' folder, written as ~/样例")
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    client = mcp.ToolClient(args.socket)
    root = os.path.realpath(args.root)
    out = ["# 应用页样例（search#122）", "",
           "`scripts/app_page_samples.py` 录的：合成文件（`testbed/zh` 的拷贝，写成 `~/样例`），开发版 `serve`，没连主控（只按字词搜，"
           "所以没有 `meaning`）。点按都带 `surfaceId: search-app`。字段的意思见 `docs/窗口接口.md`「应用页的原始数据」。", ""]

    def shown(value):
        text = json.dumps(value, ensure_ascii=False, indent=2)
        return text.replace(root, "~/样例")

    def section(title, note=None):
        out.extend([f"## {title}", ""])
        if note:
            out.extend([note, ""])

    def resource(uri):
        out.extend([f"`{uri}`", "", "```json", shown(client.read_json(uri)), "```", ""])

    def tap(arguments, user_action=TAP):
        answer = client.call_tool("search_settings_apply", arguments, user_action=user_action)
        result = {"error": answer.code, "text": answer.text} if answer.is_error else {"text": answer.text, **answer.structured}
        out.extend([f"`search_settings_apply` {json.dumps(arguments, ensure_ascii=False)}"
                    + ("" if user_action else "（没有点按）"), "", "```json", shown(result), "```", ""])

    def search(arguments):
        # The search box sends the user's action with a search it remembers; the model's own searches don't.
        typed = {**TAP, "surfaceId": "search-box"} if arguments.get("remember") else None
        answer = client.call_tool("search_query", arguments, user_action=typed)
        hits = [{k: h.get(k) for k in HIT_FIELDS if k in h} for h in answer.structured.get("hits") or []][:3]
        out.extend([f"`search_query` {json.dumps(arguments, ensure_ascii=False)}（前 3 条，只列和原因有关的字段）", "",
                    "```json", shown(hits), "```", ""])

    def wait_ready(seconds=30):
        deadline = time.time() + seconds
        while time.time() < deadline:
            if client.read_json("data/index").get("state") == "ready":
                return
            time.sleep(0.5)

    wait_ready()
    section("1. 选好了、都读完了（自动）")
    for uri in ("data/recent", "data/scope", "data/permissions", "data/index", "summary"):
        resource(uri)

    section("2. 搜：为什么命中", "`remember: true` 是窗口的搜索框搜的，带着用户的操作（`ai.luoke/user-action`），记进最近搜过的；agent 自己搜的不记。")
    search({"query": "团队版怎么收费", "remember": True})
    search({"query": "客户名单", "remember": True})
    search({"query": "物业费"})
    search({"kinds": ["doc"]})
    resource("data/recent")

    section("3. 手动，再点「立即索引」", "手动时常驻不看文件夹：新文件要点了「立即索引」才读进来。")
    tap({"mode": "manual"})
    resource("data/index")
    with open(os.path.join(root, "office", "新的会议纪要.md"), "w", encoding="utf-8") as note:
        note.write("# 会议纪要\n下周三前定好团队版的价格。\n")
    time.sleep(2)
    search({"query": "会议纪要"})
    tap({"index_now": True})
    # The resident walks and reads on its own queue: until the new file is found (or 20 s).
    deadline = time.time() + 20
    while time.time() < deadline and not client.call_tool("search_query", {"query": "会议纪要"}).structured.get("hits"):
        time.sleep(0.5)
    wait_ready()
    resource("data/index")
    search({"query": "会议纪要"})
    tap({"mode": "auto"})

    section("4. 文件开关", "关了：不读文件夹，结果里不出文件；已读的留着，再打开就又搜得到。")
    tap({"files": False})
    resource("data/permissions")
    resource("summary")
    search({"query": "团队版怎么收费"})
    tap({"files": True})
    search({"query": "团队版怎么收费"})

    section("5. 别的点按")
    tap({"add_folder": True})
    tap({"remove_folder": json.loads(json.dumps(client.read_json("data/scope")))["folders"][0]["id"]}, user_action=None)
    tap({"files": False, "mode": "manual"})
    tap({"clear_recent": True})
    resource("data/recent")

    os.remove(os.path.join(root, "office", "新的会议纪要.md"))
    with open(args.out, "w", encoding="utf-8") as file:
        file.write("\n".join(out).rstrip() + "\n")
    print(f"wrote {args.out}")


if __name__ == "__main__":
    main()
