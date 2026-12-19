"""Convert the supplied 24-frame GIF into transparent PNGs for Godot."""

from pathlib import Path
import sys

from PIL import Image


def remove_white_matting(frame: Image.Image) -> Image.Image:
    """Recover foreground opacity from pixels blended over a white background."""
    source = frame.convert("RGB")
    result = Image.new("RGBA", source.size)
    output = []
    for red, green, blue in source.get_flattened_data():
        alpha = 255 - min(red, green, blue)
        if alpha < 8:
            output.append((0, 0, 0, 0))
            continue
        white_part = 255 - alpha
        output.append(
            (
                round(max(0, red - white_part) * 255 / alpha),
                round(max(0, green - white_part) * 255 / alpha),
                round(max(0, blue - white_part) * 255 / alpha),
                alpha,
            )
        )
    result.putdata(output)
    return result


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("Usage: python tools/import_run_gif.py INPUT.gif OUTPUT_DIR")
    source = Path(sys.argv[1])
    destination = Path(sys.argv[2])
    destination.mkdir(parents=True, exist_ok=True)

    with Image.open(source) as gif:
        if gif.n_frames != 24:
            raise ValueError(f"Expected 24 frames, found {gif.n_frames}")
        durations = []
        for index in range(gif.n_frames):
            gif.seek(index)
            durations.append(gif.info.get("duration", 0))
            remove_white_matting(gif.convert("RGBA")).save(
                destination / f"run_{index:02d}.png"
            )
    print(f"Exported 24 frames to {destination}; total {sum(durations)} ms")


if __name__ == "__main__":
    main()
