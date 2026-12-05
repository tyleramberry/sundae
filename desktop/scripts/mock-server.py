#!/usr/bin/env python3
"""Canned Sundae API for exercising the desktop UI without Supabase,
Google, or Anthropic. Every route requires a bearer token, like the real
server. Run, then launch a debug build against it:

  python3 scripts/mock-server.py 8787 &
  SUNDAE_SERVER_URL=http://localhost:8787 \
  SUNDAE_DEBUG_SESSION='{"accessToken":"aaa.bbb.ccc","refreshToken":"r","expiresAt":4102444800,"email":"demo@sundaeplanner.com","supabaseUrl":"http://localhost:8787","supabaseAnonKey":"anon"}' \
  swift run Sundae
"""
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

WEEK = "2026-12-06"
LABEL = "Dec 6 – 12"
ROLES = ["Founder", "Dad", "Student"]


def block(day, start, end, conflict=None):
    b = {"start": f"2026-12-{day:02d}T{start}:00.000-07:00", "end": f"2026-12-{day:02d}T{end}:00.000-07:00"}
    if conflict:
        b["conflictsWith"] = conflict
    return b


ACTIONS = [
    {"role": "Founder", "description": "Ship desktop beta", "type": "goal", "preferredTime": "09:00", "durationMinutes": 120, "weekday": 1},
    {"role": "Dad", "description": "Bike ride with kids", "type": "habit", "cadenceCount": 3, "preferredTime": "17:30", "durationMinutes": 60,
     "recurrence": {"pattern": "weekly", "days": ["MO", "WE", "FR"]}},
    {"role": "Student", "description": "Strategy case write-up", "type": "project"},
]
PROPOSED = [
    {**ACTIONS[0], "blocks": [block(7, "09:00", "11:00", "Team standup")]},
    {**ACTIONS[1], "blocks": [block(7, "17:30", "18:30"), block(9, "17:30", "18:30"), block(11, "17:30", "18:30")]},
    {**ACTIONS[2], "blocks": []},
]
EVENTS = [
    {"id": "e1", "summary": "Team standup", "start": {"dateTime": "2026-12-07T09:30:00-07:00"}, "end": {"dateTime": "2026-12-07T10:00:00-07:00"}},
    {"id": "e2", "summary": "MSB 380 lecture", "start": {"dateTime": "2026-12-08T11:00:00-07:00"}, "end": {"dateTime": "2026-12-08T12:15:00-07:00"}},
    {"id": "e3", "summary": "Investor call", "start": {"dateTime": "2026-12-10T14:00:00-07:00"}, "end": {"dateTime": "2026-12-10T15:00:00-07:00"}},
    {"id": "e4", "summary": "Finals week", "start": {"date": "2026-12-11"}, "end": {"date": "2026-12-12"}},
]

ITEMS = {
    "Founder": [
        {"id": "i1", "title": "Ship desktop beta", "type": "goal", "done": True, "percent": None},
        {"id": "i2", "title": "Customer calls", "type": "habit", "done": False, "percent": None},
        {"id": "i3", "title": "Pricing page", "type": "project", "done": False, "percent": 60},
    ],
    "Dad": [
        {"id": "i4", "title": "Bike ride with kids", "type": "habit", "done": True, "percent": None},
        {"id": "i5", "title": "Bedtime stories", "type": "habit", "done": True, "percent": None},
    ],
    "Student": [
        {"id": "i6", "title": "Strategy case write-up", "type": "project", "done": False, "percent": 20},
    ],
}


def kpi(items):
    done = sum(1 for i in items if (i["percent"] or 0) >= 100 if i["type"] == "project") + sum(1 for i in items if i["type"] != "project" and i["done"])
    return done, len(items), (round(done / len(items) * 100) if items else None)


def dashboard():
    tiles = []
    for role in ROLES:
        n, d, p = kpi(ITEMS[role])
        tiles.append({"role": role, "numerator": n, "denominator": d, "percent": p, "items": ITEMS[role]})
    return {"weekStart": WEEK, "weekLabel": LABEL, "roles": tiles}


GET = {
    "/api/billing/plan": lambda q: {"plan": {"kind": "free", "completedSessions": 1, "limit": 3}},
    "/api/dashboard": lambda q: dashboard(),
    "/api/dashboard/summary": lambda q: {"lastWeekPercent": 58, "sixWeekAveragePercent": 64, "streakWeeks": 4, "masterScore": 67,
                                         "masterScoreHistory": [{"weekStart": w, "masterScore": s} for w, s in
                                                                [("2026-11-01", 41), ("2026-11-08", 55), ("2026-11-15", 49), ("2026-11-22", 62), ("2026-11-29", 58)]]},
    "/api/dashboard/trend": lambda q: {"role": q.get("role", ""), "currentWeekStart": WEEK, "weeks": [
        {"weekStart": "2026-11-01", "numerator": 1, "denominator": 3, "percent": 33},
        {"weekStart": "2026-11-08", "numerator": 0, "denominator": 0, "percent": None},
        {"weekStart": "2026-11-15", "numerator": 2, "denominator": 3, "percent": 67},
        {"weekStart": "2026-11-22", "numerator": 3, "denominator": 4, "percent": 75},
        {"weekStart": "2026-11-29", "numerator": 2, "denominator": 4, "percent": 50},
        {"weekStart": WEEK, "numerator": 2, "denominator": 3, "percent": 67}]},
    "/api/onboarding/complete": lambda q: {"answers": {"roles": ROLES, "answers": []}},
    "/api/calendar/events": lambda q: {"items": EVENTS},
    "/api/weekly-session/transcript": lambda q: {
        "weekStart": WEEK, "weekLabel": LABEL, "committedActions": [],
        "freeTier": {"reached": False, "completedSessions": 1, "limit": 3}, "lastWeekStats": [],
        "transcript": {
            "weekStart": WEEK,
            "displayTurns": [
                {"from": "engine", "text": "Welcome back! Last week you hit **58%**. Let's start with Founder — how did *Ship desktop beta* go?"},
                {"from": "user", "text": "Got most of it done. This week I want to finish it Monday morning, 2 hours."},
                {"from": "engine", "text": "Locked in: Monday 9:00 for 2 hours. Now Dad — anything with the kids this week?"},
                {"from": "user", "text": "Bike rides Mon/Wed/Fri at 5:30, an hour each, and keep it repeating."},
            ],
            "actionsSoFar": ACTIONS, "completedThisWeek": False,
            "pendingProposed": PROPOSED, "pendingSessionActions": ACTIONS,
        },
    },
}

POST = {
    "/api/weekly-items/log": lambda b: {"item": {"id": b.get("id")}},
    "/api/weekly-session/step": lambda b: {"reply": "Got it. Anything else?", "actionsSoFar": ACTIONS, "weekStart": WEEK, "weekLabel": LABEL},
    "/api/weekly-session/propose": lambda b: {"proposed": PROPOSED, "weekStart": WEEK, "weekLabel": LABEL},
    "/api/weekly-session/revise": lambda b: {"reply": "Moved it.", "actions": b.get("actions", [])},
    "/api/weekly-session/confirm": lambda b: {"ok": True, "itemsCreated": 3, "recapEmailSent": True, "unplacedCount": 0, "overlappingCount": 1, "message": "3 items written to your calendar."},
}


class Handler(BaseHTTPRequestHandler):
    def _send(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _route(self, table, arg):
        url = urlparse(self.path)
        auth = self.headers.get("Authorization", "")
        print(f"{self.command} {url.path} auth={'bearer' if auth.startswith('Bearer ') else 'none'}", flush=True)
        if not auth.startswith("Bearer "):
            return self._send(401, {"error": "Not signed in"})
        handler = table.get(url.path)
        if not handler:
            return self._send(404, {"error": f"No mock for {url.path}"})
        self._send(200, handler(arg(url)))

    def do_GET(self):
        self._route(GET, lambda url: dict(p.split("=", 1) for p in url.query.split("&") if "=" in p))

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = json.loads(self.rfile.read(length) or b"{}")
        self._route(POST, lambda url: body)

    do_PATCH = do_POST

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8787
    POST["/api/onboarding/roles"] = lambda b: {"ok": True, "roles": b.get("roles")}
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
