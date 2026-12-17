"""Shared bits of the agent usage collectors (scripts/morpher-agent-usage-*).

Each collector prints one JSON record; morpher-agent-usage-update stores it
where AgentsData.qml reads it.
"""

import json
import math
import os
import re
import tempfile
import time
import urllib.error
import urllib.request
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "morpher" / "agent-usage"
# a kept limits answer stands in for a new probe this long (s), unless --force
PROBE_REUSE = 15


def warn(text):
  print(f"{Path(os.sys.argv[0]).name}: {text}", file=os.sys.stderr)


def number(value):
  """A count or time from disk or the network; 0 when it can't be trusted."""
  if isinstance(value, bool):
    return 0
  try:
    n = float(value or 0)
  except (TypeError, ValueError, OverflowError):
    return 0
  return round(n) if math.isfinite(n) and 0 <= n < 1e15 else 0


def tokens(usage, *keys):
  """The first of `keys` present in `usage`, as a count (strings don't count)."""
  for key in keys:
    if key in usage:
      value = usage[key]
      return number(value) if isinstance(value, (int, float)) and not isinstance(value, bool) else 0
  return 0


def obj(value):
  return value if isinstance(value, dict) else {}


def day_of(value):
  """The local YYYY-MM-DD a time falls on; None for a time that can't be trusted."""
  if isinstance(value, str) and re.fullmatch(r"[0-9]{1,20}", value.strip()):
    value = int(value.strip())
  if value is None or isinstance(value, bool):
    return None
  try:
    if isinstance(value, (int, float)):
      if number(value) <= 0:
        return None
      seconds = math.floor(value)
      parsed = datetime.fromtimestamp(seconds / 1000 if seconds > 10_000_000_000 else seconds)
    else:
      parsed = datetime.fromisoformat(str(value).strip().replace("Z", "+00:00"))
      if parsed.tzinfo is not None:
        parsed = parsed.astimezone()
  except (OverflowError, OSError, ValueError):
    return None
  return parsed.strftime("%Y-%m-%d") if 2000 <= parsed.year <= 2100 else None


def moment_of(value):
  """Epoch seconds of a time, None when there is none."""
  if value is None or isinstance(value, bool):
    return None
  if isinstance(value, str) and re.fullmatch(r"[0-9]{1,20}", value.strip()):
    value = int(value.strip())
  if isinstance(value, (int, float)):
    seconds = math.floor(number(value))
    return seconds / 1000 if seconds > 10_000_000_000 else float(seconds)
  try:
    return datetime.fromisoformat(str(value).strip().replace("Z", "+00:00")).timestamp()
  except (OverflowError, OSError, ValueError):
    return None


def iso_reset(value):
  """A reset time (epoch s/ms or ISO) as an ISO string, "" for none."""
  raw = "" if value is None else str(value).strip()
  if raw.isdigit():
    ts = int(raw)
    try:
      return datetime.fromtimestamp((ts if ts >= 1e12 else ts * 1000) / 1000, timezone.utc).isoformat()
    except (OverflowError, OSError, ValueError):
      return raw
  try:
    return datetime.fromisoformat(raw.replace("Z", "+00:00")).isoformat() if raw else ""
  except ValueError:
    return raw


def read_json(path):
  try:
    data = json.loads(Path(path).read_text(encoding="utf-8"))
  except (OSError, ValueError):
    return {}
  return data if isinstance(data, dict) else {}


def write_json(path, payload):
  """Replace `path` atomically (collectors run side by side)."""
  path = Path(path)
  path.parent.mkdir(parents=True, exist_ok=True)
  fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=path.name + ".", suffix=".tmp")
  try:
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
      handle.write(json.dumps(payload, separators=(",", ":")) + "\n")
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)
  except BaseException:
    Path(tmp).unlink(missing_ok=True)
    raise


# ---- the record ----

def bucket():
  return {"inputTokens": 0, "outputTokens": 0, "cacheReadInputTokens": 0, "cacheCreationInputTokens": 0}


class Stats:
  """Totals per day and per model, turned into the record's stats by snapshot()."""

  def __init__(self):
    now = datetime.now().date()
    self.today = now.strftime("%Y-%m-%d")
    self.week = [(now - timedelta(days=n)).strftime("%Y-%m-%d") for n in range(6, -1, -1)]
    self.recent = dict.fromkeys(self.week, 0)  # tokens per day, despite the field name messageCount
    self.prompts = self.today_prompts = self.today_tokens = 0
    self.sessions, self.today_sessions, self.dates = set(), set(), set()
    self.today_by_model, self.models = {}, {}

  def add_prompts(self, day, session, count=1):
    """Prompts with no tokens of their own; a count of 0 still marks the session in use."""
    self.prompts += count
    if session is not None:
      self.sessions.add(session)
    if day is not None:
      self.dates.add(day)
      if day == self.today:
        self.today_prompts += count
        if session is not None:
          self.today_sessions.add(session)

  def add(self, day, session, model, inp, out, read, write, prompts=0):
    total = inp + out + read + write
    if total <= 0:
      self.add_prompts(day, session, prompts)
      return
    self.add_prompts(day, session, prompts)
    b = self.models.setdefault(model, bucket())
    b["inputTokens"] += inp
    b["outputTokens"] += out
    b["cacheReadInputTokens"] += read
    b["cacheCreationInputTokens"] += write
    if day in self.recent:
      self.recent[day] += total
    if day == self.today:
      self.today_tokens += total
      self.today_by_model[model] = self.today_by_model.get(model, 0) + total

  def snapshot(self):
    return {
      "todayPrompts": self.today_prompts,
      "todaySessions": len(self.today_sessions),
      "todayTotalTokens": self.today_tokens,
      "todayTokensByModel": self.today_by_model,
      "recentDays": [{"date": d, "messageCount": self.recent[d]} for d in self.week],
      "totalPrompts": self.prompts,
      "totalSessions": len(self.sessions),
      "activeDays": len(self.dates),
      "activeDates": sorted(self.dates),
      "modelUsage": self.models,
    }


def record(agent_id, name, **fields):
  """A full record: unused agent (ready false, which the panel skips) plus `fields`."""
  out = {
    "schemaVersion": 1, "id": agent_id, "name": name,
    "updatedAt": datetime.now(timezone.utc).isoformat(),
    "ready": False, "hasLocalStats": False, "hasPromptStats": True, "tierLabel": "",
    "usageStatusText": "", "authHelpText": "", "limits": [], "limitsStale": False, "limitsFetchedAt": 0,
  }
  out.update(Stats().snapshot())
  out.update(fields)
  return out


def emit(rec, sort_keys=False):
  print(json.dumps(rec, separators=(",", ":"), sort_keys=sort_keys, allow_nan=False))


# ---- kept limits ----

class LimitsCache:
  """One sign-in's last good limits answer. Windows whose reset has passed read back as 0%."""

  def __init__(self, path):
    self.path = Path(path)
    self.data = read_json(self.path)
    stamp = self.data.get("fetchedAtMs")
    self.fetched_at = max(0, int(stamp)) if isinstance(stamp, (int, float)) and not isinstance(stamp, bool) and math.isfinite(stamp) else 0
    now = datetime.now(timezone.utc)
    kept = self.data.get("limits")
    self.limits = [w if _open(w, now) else dict(w, percent=0.0, resetsAt="")
                   for w in (kept if isinstance(kept, list) else []) if isinstance(w, dict)]

  def younger_than(self, seconds):
    return 0 <= time.time() - self.fetched_at / 1000 < seconds

  def fresh(self, force, allow_empty=False):
    if force or not self.younger_than(PROBE_REUSE):
      return False
    return bool(self.limits) or (allow_empty and self.fetched_at > 0)

  def save(self, limits, **extra):
    stamp = int(time.time() * 1000)
    payload = {"fetchedAtMs": stamp, "limits": limits, **extra}
    try:
      write_json(self.path, payload)
    except OSError as exc:
      warn(f"could not write limits cache ({exc})")
    self.data, self.fetched_at, self.limits = payload, stamp, limits
    return stamp


def _open(window, now):
  raw = str(window.get("resetsAt") or "")
  try:
    at = datetime.fromisoformat(raw.replace("Z", "+00:00")) if raw else None
  except ValueError:
    return True
  if at is None:
    return True
  return (at if at.tzinfo else at.replace(tzinfo=timezone.utc)) > now


# ---- http ----

class HttpError(Exception):
  """status = HTTP status of a refusal (0 = none); transport = no server reached."""

  def __init__(self, status=0, transport=False, headers=None):
    super().__init__(f"HTTP {status}" if status else ("unreachable" if transport else "invalid answer"))
    self.status, self.transport, self.headers = status, transport, headers


class _NoRedirect(urllib.request.HTTPRedirectHandler):
  # a redirect would carry the bearer token to another host
  def redirect_request(self, *args):
    return None


_opener = urllib.request.build_opener(_NoRedirect())


def get_json(url, headers, body=None, timeout=10):
  data = None if body is None else json.dumps(body).encode()
  request = urllib.request.Request(url, data=data, headers=headers)
  try:
    with _opener.open(request, timeout=timeout) as response:
      raw = response.read(1_048_577)
  except urllib.error.HTTPError as error:
    raise HttpError(status=error.code, headers=error.headers) from None
  except OSError:
    raise HttpError(transport=True) from None
  except Exception:
    raise HttpError() from None
  if len(raw) > 1_048_576:
    raise HttpError()
  try:
    return json.loads(raw)
  except ValueError:
    raise HttpError() from None
