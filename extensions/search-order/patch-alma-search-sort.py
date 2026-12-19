# -*- coding: utf-8 -*-
"""
将 Alma 聊天关键词搜索（/api/search/threads）的排序规则：
从「匹配次数 (matchCount) 降序 -> 最后聊天时间 (updatedMs) 降序」
修改为「最后聊天时间 (updatedMs) 降序 -> 匹配次数 (matchCount) 降序」。
支持同时修改 Go 服务端（alma-server.exe）与 Node 兜底服务端（server.mjs），
具备严格字节校验与幂等性保护。
"""

import argparse
import os
import shutil
import struct
import sys

GO_BIN_DEFAULT = r".\Alma\alma-server\go\alma-server.exe"
NODE_FILE_DEFAULT = r".\Alma\alma-server\lib\server.mjs"

TARGET_FUNC_NAME = "github.com/yetone/alma/server-go/internal/threadshttp.SearchThreads.func1.2"

# SearchThreads.func1.2 的 96 字节结构：前 24 字节头 + 56 字节比较体 + 后 16 字节越界处理与填充
FUNC_PREFIX_HEX = "55 48 89 e5 48 8b 4a 10 48 39 c8 73 48 48 8b 52 08 48 69 f0 98 00 00 00"
ORIG_BODY_HEX = (
    "48 8b bc 16 90 00 00 00 48 39 cb 73 2b 48 69 cb 98 00 00 00 "
    "48 8b 9c 0a 90 00 00 00 48 39 fb 74 05 0f 9c c0 5d c3 "
    "48 8b 5c 16 70 48 8b 4c 0a 70 48 39 d9 0f 9c c0 5d c3"
)
PATCHED_BODY_HEX = (
    "48 8b 7c 16 70 48 39 cb 73 2e 48 69 cb 98 00 00 00 "
    "48 8b 5c 0a 70 48 39 fb 74 05 0f 9c c0 5d c3 "
    "48 8b 9c 16 90 00 00 00 48 8b 8c 0a 90 00 00 00 48 39 d9 0f 9c c0 5d c3"
)

NODE_ORIG = "E.sort((S,T)=>T.matchCount!==S.matchCount?T.matchCount-S.matchCount:T.updatedMs-S.updatedMs);"
NODE_PATCHED = "E.sort((S,T)=>T.updatedMs!==S.updatedMs?T.updatedMs-S.updatedMs:T.matchCount-S.matchCount);"


def find_go_func_file_offset(data: bytes, target_name: str) -> tuple[int, int]:
    """解析 PE .text 与 Go 1.20+ gopclntab，返回目标函数的文件偏移与大小。"""
    pe_off = struct.unpack_from("<I", data, 0x3C)[0]
    if data[pe_off : pe_off + 4] != b"PE\x00\x00":
        raise RuntimeError("非有效 PE 文件")
    nsec = struct.unpack_from("<H", data, pe_off + 6)[0]
    opt_sz = struct.unpack_from("<H", data, pe_off + 20)[0]
    sec_off = pe_off + 24 + opt_sz

    text_raw = None
    for s in range(nsec):
        name = data[sec_off + s * 40 : sec_off + s * 40 + 8].rstrip(b"\x00")
        if name == b".text":
            text_raw = struct.unpack_from("<I", data, sec_off + s * 40 + 20)[0]
            break
    if text_raw is None:
        raise RuntimeError("未找到 .text 节")

    idx = data.find(b"\xf1\xff\xff\xff\x00\x00")
    if idx < 0:
        raise RuntimeError("未找到 Go pclntab")

    nfunc, _, text_start, funcname_offset, _, _, _, pcln_offset = struct.unpack_from("<8Q", data, idx + 8)
    ftab = idx + pcln_offset
    funcnames = idx + funcname_offset

    for i in range(nfunc):
        entry_off, func_off = struct.unpack_from("<II", data, ftab + i * 8)
        name_off = struct.unpack_from("<i", data, ftab + func_off + 4)[0]
        end = data.find(b"\x00", funcnames + name_off)
        name = data[funcnames + name_off : end].decode("utf-8", errors="replace")
        if name == target_name:
            next_entry_off = struct.unpack_from("<I", data, ftab + (i + 1) * 8)[0]
            size = next_entry_off - entry_off
            file_off = text_raw + entry_off
            return file_off, size

    raise RuntimeError(f"在 gopclntab 中未找到函数: {target_name}")


def patch_go_binary(go_bin_path: str, stage_only: bool) -> str:
    """对 Go 二进制进行校验并生成 .patched 阶段文件（必要时原地替换）。"""
    with open(go_bin_path, "rb") as f:
        data = bytearray(f.read())

    func_off, func_size = find_go_func_file_offset(bytes(data), TARGET_FUNC_NAME)
    print(f"[Go] 定位到 {TARGET_FUNC_NAME}: file_off={hex(func_off)}, size={func_size}B")

    prefix = bytes.fromhex(FUNC_PREFIX_HEX)
    orig_body = bytes.fromhex(ORIG_BODY_HEX)
    patched_body = bytes.fromhex(PATCHED_BODY_HEX)

    if len(orig_body) != 56 or len(patched_body) != 56:
        raise RuntimeError("补丁字节长度异常，中止")

    actual_prefix = bytes(data[func_off : func_off + len(prefix)])
    if actual_prefix != prefix:
        raise RuntimeError(
            f"函数前缀不匹配！期望 {prefix.hex(' ')}，实际 {actual_prefix.hex(' ')}"
        )

    body_start = func_off + len(prefix)
    body_end = body_start + len(orig_body)
    actual_body = bytes(data[body_start:body_end])

    if actual_body == patched_body:
        print("[Go] 检测到已经应用过补丁，跳过修改。")
        return go_bin_path

    if actual_body != orig_body:
        raise RuntimeError(
            f"函数体字节与预期原版不一致（可能 Alma 已更新），拒绝打补丁！\n"
            f"实际: {actual_body.hex(' ')}"
        )

    data[body_start:body_end] = patched_body
    staged_path = go_bin_path + ".patched"
    with open(staged_path, "wb") as f:
        f.write(data)
    print(f"[Go] 已生成验证用暂存文件: {staged_path}")

    if not stage_only:
        bak_path = go_bin_path + ".running-bak-20261209"
        if os.path.exists(bak_path):
            os.remove(bak_path)
        os.replace(go_bin_path, bak_path)
        os.replace(staged_path, go_bin_path)
        print(f"[Go] 已原子替换 {go_bin_path}（原运行中文件暂存为 {bak_path}）")
        return go_bin_path

    return staged_path


def patch_node_server(node_path: str) -> None:
    """修改 Node 兜底服务端 server.mjs 中的排序逻辑。"""
    with open(node_path, "r", encoding="utf-8") as f:
        content = f.read()

    if NODE_PATCHED in content and NODE_ORIG not in content:
        print("[Node] 检测到 server.mjs 已经应用过补丁，跳过修改。")
        return

    count = content.count(NODE_ORIG)
    if count != 1:
        raise RuntimeError(f"server.mjs 中目标排序片段出现次数为 {count}（期望为 1），拒绝修改")

    new_content = content.replace(NODE_ORIG, NODE_PATCHED, 1)
    with open(node_path, "w", encoding="utf-8", newline="") as f:
        f.write(new_content)
    print(f"[Node] 已更新排序逻辑: {node_path}")


def main() -> int:
    parser = argparse.ArgumentParser(description="修改 Alma 搜索结果排序为最近聊天时间优先")
    parser.add_argument("--go-bin", default=GO_BIN_DEFAULT, help="alma-server.exe 路径")
    parser.add_argument("--node-file", default=NODE_FILE_DEFAULT, help="server.mjs 路径")
    parser.add_argument(
        "--stage-only",
        action="store_true",
        help="只生成 Go 的 .patched 文件并修改 server.mjs，不直接替换运行中的 alma-server.exe",
    )
    args = parser.parse_args()

    patch_go_binary(args.go_bin, stage_only=args.stage_only)
    patch_node_server(args.node_file)
    return 0


if __name__ == "__main__":
    sys.exit(main())
