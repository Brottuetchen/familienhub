"""Connector layer over the connected services."""

from app.connectors.registry import get_registry, registry

__all__ = ["registry", "get_registry"]
