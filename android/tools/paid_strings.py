"""Which UI strings speak of a paid version, a purchase or a donation.

The Google Play edition never mentions one (docs/PRO.md), so both generators leave these out of what
it ships: gen_strings.py from its string catalog, ../../desktop/tools/gen_strings.py from the native
core's table when it is built with `--features free-only`.
"""
import re

_KEY = re.compile(
    r"\bPro\b|App Store|Miller Suite|"
    r"(?i:licen[cs]e key|unlock|purchase|\bbuy\b|\bpaid\b|\bpayment\b|\bprice\b|\bchip in\b|"
    r"nothing to restore|free (?:disk )?speed tests|unlimited speed tests|more than 2 speed tests|\(free is )|"
    r"^Free: |^Activate$|^Support Blip$|^Support Future Development$"
)
_TRANSLATION = re.compile(r"Blip Pro|Miller Suite|App Store")


def is_paid(key, row):
    """key: the English text. row: its translations."""
    return bool(_KEY.search(key)) or any(_TRANSLATION.search(text) for text in row)
