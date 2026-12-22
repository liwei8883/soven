"""Chat channels: your Soven inside Feishu, DingTalk, WeCom and Telegram.

Everything the vendors need is imported lazily; this package imports with none of their
SDKs installed. See ``docs/channels.md``.
"""

from soven.channels.base import Channel, ChannelStatus, Field, InboundFile, InboundMessage

__all__ = ["Channel", "ChannelStatus", "Field", "InboundFile", "InboundMessage"]
