from typing import Optional

import base64

from rich.traceback import install

from src.common.logger import get_logger
from src.config.config import global_config
from src.services.llm_service import LLMServiceClient


install(extra_lines=3)

logger = get_logger("voice_utils")

asr_model = LLMServiceClient(task_name="voice", request_type="audio")


def _detect_audio_mime(voice_bytes: bytes) -> Optional[str]:
    header = voice_bytes[:16]
    if header.startswith(b"RIFF") and header[8:12] == b"WAVE":
        return "audio/wav"
    if header.startswith(b"ID3"):
        return "audio/mpeg"
    if len(header) >= 2 and header[0] == 0xFF and (header[1] & 0xE0) == 0xE0:
        return "audio/mpeg"

    # MiMo ASR documents wav/mp3 input. NapCat get_record is configured to request wav.
    if header.startswith(b"#!SILK") or header.startswith(b"AMR") or header.startswith(b"#!AMR"):
        return None
    return "audio/wav"


async def get_voice_text(voice_bytes: bytes) -> Optional[str]:
    """
    Transcribe a voice message with the configured ASR model.

    Args:
        voice_bytes: Raw audio bytes from the incoming message.

    Returns:
        Transcribed text, or None when ASR is disabled/failed.
    """
    if not global_config.voice.enable_asr:
        logger.warning("Voice ASR is disabled, skip voice transcription")
        return None
    if not voice_bytes:
        logger.warning("Voice ASR received empty audio bytes")
        return None

    try:
        audio_mime_type = _detect_audio_mime(voice_bytes)
        if audio_mime_type is None:
            logger.warning("Voice ASR skipped unsupported audio format; MiMo expects wav/mp3")
            return None

        voice_base64 = base64.b64encode(voice_bytes).decode("utf-8")
        audio_data_url = f"data:{audio_mime_type};base64,{voice_base64}"
        transcription_result = await asr_model.transcribe_audio(audio_data_url)
        text = transcription_result.text
        if not text:
            logger.warning("Voice ASR returned empty transcription")
        return text
    except Exception as e:
        logger.error(f"Voice ASR failed: {str(e)}")
        return None
