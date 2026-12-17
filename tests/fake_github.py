"""Falešný GitHub pro testy: API a git přes HTTP nad lokálními bare repozitáři.

    python3 fake_github.py PORT SLOZKA

SLOZKA/stav.json se čte při každém dotazu, takže ho test může měnit za běhu:
  {"tokeny": {"<token>": {"login": "ja", "orgs": ["firma"], "repos": ["ja/soukrome"]}},
   "limit": false, "prihlaseni": "<token>"}
Přihlášení (Device Flow) vydá token z "prihlaseni", jakmile někdo otevře /login/device.
Repozitáře jsou v SLOZKA/repos/<vlastník>/<repo>.git, dotazy se píší do SLOZKA/dotazy.log
(jen metoda a cesta, bez tokenu).
"""
import base64
import json
import os
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

PORT, SLOZKA = int(sys.argv[1]), sys.argv[2]
REPOS = os.path.join(SLOZKA, "repos")


def bez(text, zacatek="", konec=""):
    """Odřízne předponu a příponu (str.removeprefix umí až Python 3.9)."""
    if zacatek and text.startswith(zacatek):
        text = text[len(zacatek):]
    if konec and text.endswith(konec):
        text = text[:-len(konec)]
    return text


class GitHub(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def stav(self):
        with open(os.path.join(SLOZKA, "stav.json")) as f:
            return json.load(f)

    def posli(self, kod, telo=b"", hlavicky=None):
        self.send_response(kod)
        for k, v in (hlavicky or {}).items():
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(telo)))
        self.end_headers()
        self.wfile.write(telo)

    def posli_json(self, kod, data, hlavicky=None):
        self.posli(kod, json.dumps(data).encode(),
                   dict({"Content-Type": "application/json"}, **(hlavicky or {})))

    def obsluz(self):
        u = urlsplit(self.path)
        with open(os.path.join(SLOZKA, "dotazy.log"), "a") as f:
            f.write(self.command + " " + self.path + "\n")
        if u.path.startswith("/api/v3/"):
            self.api(u.path[len("/api/v3"):], parse_qs(u.query))
        elif u.path.startswith("/login/"):
            self.prihlaseni(u.path)
        else:
            self.git(u)

    do_GET = do_POST = obsluz

    def prihlaseni(self, cesta):
        self.telo()
        potvrzeno = os.path.join(SLOZKA, "potvrzeno")
        if cesta == "/login/device":
            open(potvrzeno, "w").close()
            return self.posli(200, "Falešný GitHub: přihlášení potvrzeno.".encode(),
                              {"Content-Type": "text/plain; charset=utf-8"})
        if cesta == "/login/device/code":
            if os.path.exists(potvrzeno):
                os.remove(potvrzeno)
            return self.posli_json(200, {"device_code": "zarizeni", "user_code": "WDJB-MJHT",
                                         "verification_uri": "http://127.0.0.1:%d/login/device" % PORT,
                                         "expires_in": 900, "interval": 1})
        if os.path.exists(potvrzeno):
            return self.posli_json(200, {"access_token": self.stav()["prihlaseni"], "token_type": "bearer"})
        self.posli_json(200, {"error": "authorization_pending"})

    def api(self, cesta, dotaz):
        telo = self.telo()
        s = self.stav()
        if s.get("limit"):
            return self.posli_json(403, {"message": "rate limit"}, {"X-RateLimit-Remaining": "0"})
        ja = s["tokeny"].get(bez(self.headers.get("Authorization", ""), "Bearer "))
        if not ja:
            return self.posli_json(401, {"message": "Bad credentials"})
        if cesta == "/user":
            return self.posli_json(200, {"login": ja["login"], "name": ja["login"].title(),
                                         "avatar_url": "http://x/a.png"})
        if cesta == "/user/orgs":   # po jedné na stránku, ať se zkouší stránkování
            n = int(dotaz.get("page", ["1"])[0])
            h = {}
            if n < len(ja["orgs"]):
                h["Link"] = '<http://127.0.0.1:%d/api/v3/user/orgs?page=%d>; rel="next"' % (PORT, n + 1)
            return self.posli_json(200, [{"login": o} for o in ja["orgs"][n - 1:n]], h)
        # "omezene_org": organizace s omezením OAuth aplikací, "sso_org": se SAML SSO (GITHUB-SPEC 3.3)
        casti = cesta.split("/")
        org = casti[2] if len(casti) > 2 and casti[1] in ("repos", "orgs") else None
        if org in s.get("sso_org", []):
            return self.posli_json(403, {"message": "Resource protected by organization SAML enforcement."},
                                   {"X-GitHub-SSO": "required; url=http://127.0.0.1:%d/orgs/%s/sso?authorization_request=ABC" % (PORT, org)})
        if org in s.get("omezene_org", []):
            return self.posli_json(403, {"message": "Although you appear to have the correct authorization credentials, the `%s` organization has enabled OAuth App access restrictions, meaning that data access to third-parties is limited." % org})
        if self.command == "GET" and cesta == "/user/repos":   # po dvou na stránku
            n = int(dotaz.get("page", ["1"])[0])
            vse = sorted(ja["repos"])
            h = {}
            if n * 2 < len(vse):
                h["Link"] = '<http://127.0.0.1:%d/api/v3/user/repos?page=%d>; rel="next"' % (PORT, n + 1)
            return self.posli_json(200, [{
                "full_name": r, "name": r.split("/")[1], "owner": {"login": r.split("/")[0]},
                "private": r not in s.get("verejne", []), "archived": r in s.get("archivovane", []),
                "fork": False, "pushed_at": "2026-12-%02dT10:00:00Z" % (1 + i % 28),
                "description": "Repo " + r, "html_url": "http://127.0.0.1:%d/%s" % (PORT, r), "size": 12}
                for i, r in enumerate(vse)][(n - 1) * 2:n * 2], h)
        if self.command == "POST" and (cesta == "/user/repos" or
                                       (cesta.startswith("/orgs/") and cesta.endswith("/repos"))):
            return self.zaloz(s, ja, cesta, json.loads(telo or b"{}"))
        if cesta.startswith("/repos/") and bez(cesta, "/repos/") in ja["repos"]:
            # "jen_cteni": repozitáře, kam účet nesmí zapisovat (API to přizná)
            return self.posli_json(200, {"full_name": bez(cesta, "/repos/"),
                                         "permissions": {"pull": True,
                                                         "push": bez(cesta, "/repos/") not in s.get("jen_cteni", [])}})
        self.posli_json(404, {"message": "Not Found"})

    def zaloz(self, s, ja, cesta, data):
        """Založení repa (POST /user/repos, /orgs/X/repos): bare repo + zápis do stav.json."""
        vlastnik = ja["login"] if cesta == "/user/repos" else cesta.split("/")[2]
        if vlastnik != ja["login"] and vlastnik not in ja["orgs"]:
            return self.posli_json(404, {"message": "Not Found"})
        if vlastnik in s.get("zakaz_zakladani", []):
            return self.posli_json(403, {"message": "Member cannot create repositories"})
        jmeno = "%s/%s" % (vlastnik, data.get("name", ""))
        if os.path.exists(os.path.join(REPOS, jmeno + ".git")):
            return self.posli_json(422, {"message": "name already exists on this account"})
        subprocess.run(["git", "init", "-q", "--bare", os.path.join(REPOS, jmeno + ".git")], check=True)
        for t in s["tokeny"].values():
            if t is ja or vlastnik in t["orgs"]:
                t["repos"].append(jmeno)
        s.setdefault("zalozene", []).append({"repo": jmeno, "private": data.get("private")})
        with open(os.path.join(SLOZKA, "stav.json"), "w") as f:
            json.dump(s, f)
        return self.posli_json(201, {"full_name": jmeno, "private": data.get("private"),
                                     "clone_url": "http://127.0.0.1:%d/%s.git" % (PORT, jmeno)})

    def telo(self):
        if self.headers.get("Transfer-Encoding") != "chunked":
            return self.rfile.read(int(self.headers.get("Content-Length") or 0))
        casti = []
        while True:
            n = int(self.rfile.readline(), 16)
            casti.append(self.rfile.read(n))
            self.rfile.readline()
            if n == 0:
                return b"".join(casti)

    def git(self, u):
        telo = self.telo()
        repo = bez("/".join(u.path.strip("/").split("/")[:2]), konec=".git")
        try:
            udaje = base64.b64decode(self.headers.get("Authorization", "")[6:]).decode()
            jmeno, token = udaje.split(":", 1)
        except ValueError:
            jmeno = token = ""
        ja = self.stav()["tokeny"].get(token)
        if not ja or jmeno != "x-access-token":
            return self.posli(401, hlavicky={"WWW-Authenticate": 'Basic realm="GitHub"'})
        if repo.split("/")[0] in self.stav().get("omezene_org", []) + self.stav().get("sso_org", []):
            return self.posli(403, b"Repository access blocked by organization policy")
        if repo not in ja["repos"]:
            return self.posli(404)
        # "zakazany_push": API zápis dovolí, ale git push odmítne (jako GitHub s pravidly větví)
        zapis = "git-receive-pack" in u.path or "git-receive-pack" in u.query
        if zapis and repo in self.stav().get("jen_cteni", []) + self.stav().get("zakazany_push", []):
            return self.posli(403, ("Permission to %s.git denied to %s." % (repo, ja["login"])).encode())
        env = dict(os.environ, GIT_PROJECT_ROOT=REPOS, GIT_HTTP_EXPORT_ALL="1", PATH_INFO=u.path,
                   QUERY_STRING=u.query, REQUEST_METHOD=self.command, REMOTE_USER=ja["login"],
                   CONTENT_TYPE=self.headers.get("Content-Type", ""), CONTENT_LENGTH=str(len(telo)),
                   HTTP_CONTENT_ENCODING=self.headers.get("Content-Encoding", ""),
                   GIT_PROTOCOL=self.headers.get("Git-Protocol", ""))
        ven = subprocess.run(["git", "http-backend"], input=telo, env=env,
                             stdout=subprocess.PIPE).stdout
        hlavicky, _, obsah = ven.partition(b"\r\n\r\n")
        kod, h = 200, {}
        for radek in hlavicky.decode().split("\r\n"):
            k, _, v = radek.partition(": ")
            if k == "Status":
                kod = int(v.split()[0])
            elif k:
                h[k] = v
        self.posli(kod, obsah, h)


ThreadingHTTPServer(("127.0.0.1", PORT), GitHub).serve_forever()
