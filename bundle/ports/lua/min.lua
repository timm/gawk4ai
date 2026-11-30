-- min.lua: min.awk in lua.  Shuffle the rows, learn the first
-- (1-Test) of them, guess the rest, print the abcd table.  Numeric
-- columns get a gaussian, symbolic ones get counts.
-- usage: lua min.lua [Seed=1 Test=.25 M=2 K=1] file.csv
-- vim: set et sw=2 ts=2 sts=2 cc=75 :
local _ENV = setmetatable({}, {__index = _G})
if setfenv then setfenv(1, _ENV) end   -- lua 5.1, luajit
local floor, log, sqrt = math.floor, math.log, math.sqrt

the = {Seed = 1, Test = .25, M = 2, K = 1}   -- knobs, as in BEGIN

function knobs(   f)               -- awk-ish operands: Name=value, f
  for _, s in ipairs(arg) do
    local k, v = s:match"^(%a%w*)=(.*)$"
    if k then the[k] = tonumber(v) or v else f = s end end
  return f end

function size(t,   n) n = 0        -- how many keys, not just 1..#t
  for _ in pairs(t) do n = n + 1 end; return n end

function inc(t, a, ...)            -- t[a][b].. += 1, tables as needed
  if select("#", ...) == 0 then t[a] = (t[a] or 0) + 1; return t end
  t[a] = t[a] or {}; inc(t[a], ...); return t end

function at(t, a, ...)             -- t[a][b].., nil if any is missing
  if t == nil then return nil end
  if select("#", ...) == 0 then return t[a] end
  return at(t[a], ...) end

function rint(n)                   -- 1..n, repeatable from the.Seed
  the.Seed = (16807 * the.Seed) % 2147483647
  return 1 + floor(n * the.Seed / 2147483647) end

function shuffle(t,   j)
  for i = #t, 2, -1 do j = rint(i); t[i], t[j] = t[j], t[i] end
  return t end

function cells(s,   t) t = {}      -- one csv line -> trimmed cells
  for v in (s .. ","):gmatch"(.-)," do
    t[#t + 1] = v:match"^%s*(.-)%s*$" end
  return t end

function read(file,   t, s, go) t = {}      -- rows, names set aside
  go = (file and file ~= "-") and io.lines(file) or io.lines()
  for line in go do                -- no file, or "-", means stdin
    s = line:match"^%s*(.-)%s*$"   -- only a leading # is a comment,
    if s ~= "" and s:sub(1, 1) ~= "#" then     -- spambase has a
      t[t.names and #t + 1 or "names"] = cells(s) end end  -- CHAR_#
  return t end

function head(names,   klass, num) -- ! : the class column
  num, klass = {}, 1               -- X,+,- : skip.  capital: numeric
  for c, s in ipairs(names) do
    if s:find"!$" then klass = c
    elseif not s:find"[X+-]$" and s:find"^%u" then num[c] = true end end
  return klass, num end

function learn(my, t,   h) h = t[my.klass]
  inc(my.seen, h)                  -- seen[h]: the rows of a class
  for c, v in ipairs(t) do         -- gau[h][c]: n,mu,m2 of a cell
    if c ~= my.klass and v ~= "?" then        -- cnt[h][c][v]: counts
      if my.num[c] then welford(gau(my, h, c), tonumber(v))
      else inc(my.cnt, h, c, v) end end end end

--- below here, nothing touches the model ---------------------------

function liked(my, t,   best, out, v)
  for h in pairs(my.seen) do v = like(my, h, t)
    if out == nil or v > best then best, out = v, h end end
  return out end                   -- out==nil, not `not out`: a class
                                   -- named 0 is false in awk, and the
function like(my, h, t,   p, out)  -- port keeps the same guard
  p = (my.seen[h] + the.K) / (my.rows + the.K * size(my.seen))
  out = log(p)
  for c, v in ipairs(t) do
    if c ~= my.klass and v ~= "?" then
      out = out + (my.num[c]
        and log(gauss(tonumber(v), at(my.gau, h, c)) + 1E-32)
        or  log(((at(my.cnt, h, c, v) or 0) + the.M * p)
                / (my.seen[h] + the.M))) end end
  return out end

function gauss(v, g,   s, z)       -- a column with no spread, or one
  if g == nil or g.n < 2 then return 1 end    -- this class never saw,
  s = sqrt(g.m2 / (g.n - 1))                  -- casts no vote
  if s <= 0 then return 1 end
  z = (v - g.mu) / s
  return math.exp(-z * z / 2) / (s * 2.5066282746310002) end

function gau(my, h, c)             -- the n,mu,m2 of one numeric cell
  my.gau[h] = my.gau[h] or {}
  my.gau[h][c] = my.gau[h][c] or {n = 0, mu = 0, m2 = 0}
  return my.gau[h][c] end

function welford(g, v,   d)        -- fold one cell into mu and m2
  g.n = g.n + 1
  d = v - g.mu
  g.mu = g.mu + d / g.n
  g.m2 = g.m2 + d * (v - g.mu) end

function pc(x, y) return y ~= 0 and floor(100 * x / y) or 0 end

function report(n, got, want, hit,   out, tp, fp, fn, tn)
  out = {}
  for x, w in pairs(want) do
    tp = hit[x] or 0; fp = (got[x] or 0) - tp; fn = w - tp
    tn = n - fn - fp - tp
    out[#out + 1] = {pc(tp, fn + tp), string.format(
      "%4d,%4d,%4d,%4d,%4d,%4d,%4d,%4d,%4d, %s", w, tn, fn, fp, tp,
      pc(tn + tp, n), pc(tp, fp + tp), pc(fp, tn + fp),
      pc(tp, fn + tp), x)} end
  table.sort(out, function(a, b) return a[1] > b[1] end)
  print("   n,  tn,  fn,  fp,  tp, acc, pre,  pf,  pd, class")
  for _, r in ipairs(out) do print(r[2]) end end

function main(   all, my, n, cut, got, want, hit, g)
  all = shuffle(read(knobs()))
  my = {seen = {}, gau = {}, cnt = {}}
  my.klass, my.num = head(all.names)
  n, got, want, hit = #all, {}, {}, {}
  my.rows = n - floor(n * the.Test)       -- learn to here, then guess
  for i, t in ipairs(all) do
    if i <= my.rows then learn(my, t) else
      g = liked(my, t); inc(got, g); inc(want, t[my.klass])
      hit[g] = (hit[g] or 0) + (g == t[my.klass] and 1 or 0) end end
  report(n - my.rows, got, want, hit) end

if arg and arg[0] and arg[0]:find"min%.lua$" then main() end

return _ENV
