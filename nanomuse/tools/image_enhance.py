"""Generic image preprocessing tool: EXIF orient, rotate, crop, upscale, and enhance."""

from __future__ import annotations

import json
from datetime import datetime
from pathlib import Path
from typing import Any

from nanomuse.schema import RiskLevel, ToolResult
from nanomuse.tools.base import BaseTool


class ImageEnhance(BaseTool):
    name: str = "image_enhance"
    description: str = (
        "Preprocess a workspace image for accurate visual reading: EXIF auto-orientation, "
        "optional rotation and normalized crop, 1-4x LANCZOS upscaling, and contrast/sharpness "
        "enhancement. Writes a new timestamped PNG inside the workspace."
    )
    risk: RiskLevel = RiskLevel.SAFE
    workspace: Path
    parameters: dict[str, Any] = {
        "type": "object",
        "properties": {
            "path": {
                "type": "string",
                "description": "Relative path to an image inside the workspace",
            },
            "scale": {
                "type": "number",
                "description": "Upscale factor (default 2.5, range 1.0 to 4.0)",
                "default": 2.5,
            },
            "rotate_deg": {
                "type": "integer",
                "enum": [0, 90, 180, 270],
                "description": "Additional clockwise rotation in degrees (0, 90, 180, or 270)",
                "default": 0,
            },
            "crop_box": {
                "type": "array",
                "items": {"type": "number"},
                "description": "Optional normalized crop rectangle [x1, y1, x2, y2] in 0.0..1.0",
            },
            "enhance": {
                "type": "boolean",
                "description": "Increase contrast and sharpness for small text/handwriting (default true)",
                "default": True,
            },
        },
        "required": ["path"],
    }

    def _safe_path(self, rel: str) -> Path:
        root = self.workspace.resolve()
        raw = Path(rel)
        target = raw.resolve() if raw.is_absolute() else (root / raw).resolve()
        try:
            target.relative_to(root)
        except ValueError as exc:
            raise ValueError(f"path escapes workspace: {rel}") from exc
        return target

    async def execute(
        self,
        path: str = "",
        scale: float = 2.5,
        rotate_deg: int = 0,
        crop_box: list[float] | None = None,
        enhance: bool = True,
        **_: Any,
    ) -> ToolResult:
        if not path.strip():
            return ToolResult.fail("path is required")
        try:
            src = self._safe_path(path)
        except ValueError as exc:
            return ToolResult.fail(str(exc))
        if not src.is_file():
            return ToolResult.fail(f"image not found: {path}")
        if not (1.0 <= scale <= 4.0):
            return ToolResult.fail("scale must be between 1.0 and 4.0")
        if rotate_deg not in (0, 90, 180, 270):
            return ToolResult.fail("rotate_deg must be 0, 90, 180, or 270")

        from PIL import Image, ImageOps
        from PIL import ImageEnhance as PilEnhance

        with Image.open(src) as opened:
            img = ImageOps.exif_transpose(opened)
            orig_size = img.size
            if rotate_deg:
                img = img.rotate(-rotate_deg, expand=True)
            if crop_box is not None:
                if len(crop_box) != 4:
                    return ToolResult.fail("crop_box must contain 4 numbers [x1, y1, x2, y2]")
                x1, y1, x2, y2 = (float(v) for v in crop_box)
                if not (0.0 <= x1 < x2 <= 1.0 and 0.0 <= y1 < y2 <= 1.0):
                    return ToolResult.fail(
                        "crop_box must satisfy 0 <= x1 < x2 <= 1 and 0 <= y1 < y2 <= 1"
                    )
                w, h = img.size
                img = img.crop((int(w * x1), int(h * y1), int(w * x2), int(h * y2)))

            if scale != 1.0:
                new_w = max(1, int(round(img.size[0] * scale)))
                new_h = max(1, int(round(img.size[1] * scale)))
                img = img.resize((new_w, new_h), Image.Resampling.LANCZOS)

            if enhance:
                if img.mode not in ("RGB", "L"):
                    img = img.convert("RGB")
                img = PilEnhance.Contrast(img).enhance(1.35)
                img = PilEnhance.Sharpness(img).enhance(1.6)

            stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")[:19]
            root = self.workspace.resolve()
            out_dir = root / "processed-images"
            out_dir.mkdir(parents=True, exist_ok=True)
            out_path = out_dir / f"{src.stem}_enhanced_{scale:g}x_{stamp}.png"
            img.save(out_path, format="PNG")
            final_size = img.size

        payload = {
            "source": str(src.relative_to(root)),
            "output": str(out_path.relative_to(root)),
            "original_size": list(orig_size),
            "output_size": list(final_size),
            "scale": scale,
            "rotate_deg": rotate_deg,
        }
        return ToolResult(output=json.dumps(payload, ensure_ascii=False, indent=2))
