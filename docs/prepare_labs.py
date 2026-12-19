"""为 labs/c-and-cpp 的中文 GBK 练习生成 UTF-8 副本。"""

import argparse
import os
import re
import stat
from pathlib import Path

LABS = Path(__file__).resolve().parents[1] / "labs"
HELP = """本工具只转换 labs/c-and-cpp 中的中文 GBK 源码，保留原件，跳过 UTF-8 和二进制文件。

在仓库根目录预览待转换的文件
  python -X utf8 docs/prepare_labs.py

在 labs 以外指定一个尚不存在的目录，按 labs 下的相对路径保存副本
  python -X utf8 docs/prepare_labs.py --output "中文练习 副本"
"""


class ChineseParser(argparse.ArgumentParser):
    def format_help(self):
        return HELP

    def error(self, message):
        self.exit(2, "参数有误，请按以下格式运行。\n" + HELP)


def checked_mode(path):
    info = path.lstat()
    if stat.S_ISLNK(info.st_mode) or (
        os.name == "nt" and info.st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT
    ):
        raise ValueError(f"{path} 是链接或联接点，为避免循环或越界已停止。")
    return info.st_mode


def sources(folder):
    for path in sorted(folder.iterdir()):
        mode = checked_mode(path)
        if stat.S_ISDIR(mode):
            yield from sources(path)
        elif stat.S_ISREG(mode) and path.suffix.lower() in {".c", ".cpp", ".h", ".hpp"}:
            yield path


def convert(path):
    raw = path.read_bytes()
    if re.search(rb"[\x00-\x08\x0e-\x1f\x7f]", raw):
        return None  # 疑似二进制文件
    try:
        raw.decode("utf-8")
        return None  # 包括 ASCII 和带 BOM 的 UTF-8
    except UnicodeDecodeError:
        pass

    try:
        text = raw.decode("gbk")
    except UnicodeDecodeError as error:
        raise ValueError(f"{path} 无法按 UTF-8 或 GBK 读取，请检查原编码。") from error
    if raw.startswith(b"\xef\xbb\xbf") or text.encode("gbk") != raw or not re.search(r"[\u4e00-\u9fff]", text):
        raise ValueError(f"{path} 无法确认为可无损转换的中文 GBK 源码。")
    return text.encode("utf-8")  # 按字节读写，保留原有换行和空格


def copy_new(output, copies):
    output = output.expanduser()
    if os.path.lexists(output):
        raise ValueError(f"{output} 已存在，请指定全新的输出目录。")
    output = output.resolve()
    if output == LABS or LABS in output.parents:
        raise ValueError("请选择 labs 目录以外的位置，避免把副本混入原件。")

    output.mkdir(parents=True)
    # 先逐层创建全新的子目录，避免复用已有目录或链接。
    folders = {folder for path in copies for folder in path.parents if folder.parts}
    for folder in sorted(folders, key=lambda p: len(p.parts)):
        (output / folder).mkdir()
    for relative, data in copies.items():
        target = output / relative
        with target.open("xb") as stream:
            stream.write(data)
    print(f"已生成 {len(copies)} 份 UTF-8 副本，位置为 {output}")


def main():
    parser = ChineseParser(allow_abbrev=False)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    try:
        checked_mode(LABS)
        root = LABS / "c-and-cpp"
        checked_mode(root)
        copies = {}
        for path in sources(root):
            data = convert(path)
            if data is not None:
                copies[path.relative_to(LABS)] = data

        if args.output is None:
            for relative in copies:
                print(f"GBK → UTF-8  {relative}")
            print(f"仅预览，共 {len(copies)} 份。写入副本请加 --output \"新目录\"。")
        elif copies:
            copy_new(args.output, copies)
        else:
            print("没有需要转码的文件，未创建目录。")
    except (OSError, RuntimeError, ValueError) as error:
        parser.exit(1, f"处理已停止。{error}\n")


if __name__ == "__main__":
    main()
