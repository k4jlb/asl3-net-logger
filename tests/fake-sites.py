# A stand-in for HamDB.org and QRZ.com used by tests/test-lookup.sh (listens on 127.0.0.1 only).
import http.server, sys, urllib.parse, json
HAMDB = {"K7RTP": ("ROBERT", "POORE", "ROGERSVILLE", "TN", "United States"),
         "KO4OBY": ("Nicholas", "Gamotis", "Quinton", "VA", "United States")}
QRZ = {"KO4OBY": ("NICK", "GAMOTIS", "QUINTON", "VA", "United States")}
state = {"logins": 0, "key": "abc123KEY"}
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def send(self, body, ctype="application/json"):
        b = body.encode(); self.send_response(200); self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        p = self.path.split("/")
        if self.path.startswith("/v1/"):
            c = p[2].upper()
            if c in HAMDB:
                f, n, t, s, co = HAMDB[c]
                cs = {"call": c, "fname": f, "name": n, "addr2": t, "state": s, "country": co}; st = "OK"
            else:
                cs = {k: "NOT_FOUND" for k in ("call", "fname", "name", "addr2", "state", "country")}; st = "NOT_FOUND"
            return self.send(json.dumps({"hamdb": {"version": "1", "callsign": cs, "messages": {"status": st}}}))
        self.send_response(301); self.send_header("Location", "/v1" + self.path); self.end_headers()
    def do_POST(self):
        q = dict(urllib.parse.parse_qsl(self.rfile.read(int(self.headers.get("Content-Length", 0))).decode()))
        open(sys.argv[2], "a").write(json.dumps(q) + "\n")
        if "username" in q:
            if q["username"] == "K4JLB" and q["password"] == 'p@ss "word':
                state["logins"] += 1; state["key"] = "KEY%d0123456789abcdef" % state["logins"]
                return self.send("<QRZDatabase><Session><Key>%s</Key><SubExp>non-subscriber</SubExp></Session></QRZDatabase>" % state["key"], "text/xml")
            return self.send("<QRZDatabase><Session><Error>Username/password incorrect</Error></Session></QRZDatabase>", "text/xml")
        if q.get("s") != state["key"]:
            return self.send("<QRZDatabase><Session><Error>Session Timeout</Error></Session></QRZDatabase>", "text/xml")
        c = q.get("callsign", "").upper()
        if c in QRZ:
            f, n, t, s, co = QRZ[c]
            return self.send("<QRZDatabase><Callsign><call>%s</call><fname>%s</fname><name>%s</name><addr2>%s</addr2><state>%s</state><country>%s</country></Callsign><Session><Key>%s</Key></Session></QRZDatabase>" % (c, f, n, t, s, co, state["key"]), "text/xml")
        return self.send("<QRZDatabase><Session><Error>Not found: %s</Error><Key>%s</Key></Session></QRZDatabase>" % (c, state["key"]), "text/xml")
http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
