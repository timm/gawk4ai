-- vim: set ts=2 sw=2 sts=2 et cc=75:
-- usage: gawk -f xval.awk f.csv | lua acq.lua
-- Active learning, arm acq:1nn; the Lua twin of acq.awk.
-- Protocol: :set :names :mu :sd then, per fold, ":fold k" and
-- ":t n", train rows, test rows. Prints one score per fold.
local W, B, C, P = 4, 50, 5, 256
local Xc, Yc, MU, SD = {}, {}, {}, {}  -- cols; whole-table stats
local mu, sd = {}, {}                  -- labelled-set stats
local x, y, lab, got = {}, {}, {}, {}
local n, t, fold, Set = 0, 0, 0, ""
local floor, huge = math.floor, math.huge

local function split(s,  z)            -- cells coerce once, here
  z = {}
  for v in (s..","):gmatch("([^,]*),") do
    z[#z+1] = tonumber(v) or v end
  return z end

local function head(f)
  for c, v in ipairs(f) do
    if not (v:find("^:") or v:find("X$")) then
      if v:find("[-+!]$") then Yc[c] = v:find("%+$") and 1 or 0
      else Xc[c] = v:find("^%u") and true or false end end end end

local function nrm(c, v, u, s)         -- the logistic squash
  local z = (v - (u[c] or 0)) / ((s[c] or 0) + 1e-32)
  z = z > 3 and 3 or (z < -3 and -3 or z)
  return 1 / (1 + math.exp(-1.7 * z)) end

local function gap(c, a, b)            -- x-gap by LABELLED stats
  if a == "?" and b == "?" then return 1 end
  if not Xc[c] then return a == b and 0 or 1 end  -- false = sym
  if a == "?" then a, b = b, "?" end
  if b == "?" then
    a = nrm(c, a, mu, sd); return a > .5 and a or 1 - a end
  return math.abs(nrm(c, a, mu, sd) - nrm(c, b, mu, sd)) end

local function dst(i, m,  d, k)        -- row i to centroid/row m
  d, k = 0, 0
  for c in pairs(Xc) do
    d = d + gap(c, x[i][c], m[c])^2; k = k + 1 end
  return (d / k) ^ .5 end

local function d2h(i,  d, k, g)        -- d2h by TABLE stats
  d, k = 0, 0
  for c, w in pairs(Yc) do
    if x[i][c] ~= "?" then
      g = w - nrm(c, x[i][c], MU, SD); d = d + g*g; k = k + 1
    end end
  return (d / math.max(k, 1)) ^ .5 end

local function mid(ids,  m, k, s, cnt, bst, v)  -- mean | mode
  m = {}
  for c, isnum in pairs(Xc) do
    m[c] = "?"
    if isnum then
      s, k = 0, 0
      for i in pairs(ids) do
        if x[i][c] ~= "?" then s = s + x[i][c]; k = k + 1 end end
      if k > 0 then m[c] = s / k end
    else
      cnt, bst = {}, 0
      for i in pairs(ids) do
        v = x[i][c]; cnt[v] = (cnt[v] or 0) + 1
        if cnt[v] > bst then bst, m[c] = cnt[v], v end end end end
  return m end

local function stats(  k, s, s2, v)    -- labelled mu,sd, num cols
  for c, isnum in pairs(Xc) do
    if isnum then
      k, s, s2 = 0, 0, 0
      for i in pairs(lab) do
        v = x[i][c]
        if v ~= "?" then k, s, s2 = k+1, s+v, s2+v*v end end
      if k > 0 then
        mu[c] = s / k
        v = s2/k - mu[c]^2; sd[c] = (v > 0 and v or 0) ^ .5
      end end end end

local function report(  ylo, ymu, np, pl, nl, ys, b, r, g)
  if n == 0 then return end
  ylo, ymu = huge, 0
  for i = 1, n do
    y[i] = d2h(i); ymu = ymu + y[i]
    if y[i] < ylo then ylo = y[i] end end
  ymu = ymu / n
  np, pl, lab = math.min(n, P), {}, {} -- pool: P rows spread over
  for k = 1, np do                     -- ALL rows, as active.py
    pl[k] = floor((k-1) * n / np) + 1 end
  for k = 1, W do lab[pl[k]] = true end
  nl = W
  while nl < B - C do
    stats()
    ys = {}                            -- y at best/rest border
    for i in pairs(lab) do ys[#ys+1] = y[i] end
    table.sort(ys)
    b, r = {}, {}
    for i in pairs(lab) do
      if y[i] <= ys[math.max(1, floor(nl^.5))]
      then b[i] = true else r[i] = true end end
    local bm, rm, best, pick = mid(b), mid(r), -huge
    for k = W + 1, np do
      local i = pl[k]
      if not lab[i] then
        local d = dst(i, rm) - dst(i, bm)
        if d > best then best, pick = d, i end end end
    if not pick then break end
    lab[pick] = true; nl = nl + 1 end
  stats()                              -- 1nn-rank tests; check C
  local key, ix = {}, {}
  for i = t + 1, n do
    local d, nn = huge
    for j in pairs(lab) do
      local dj = dst(i, x[j])
      if dj < d then d, nn = dj, j end end
    key[i] = y[nn]; ix[#ix+1] = i end
  table.sort(ix, function(u, v) return key[u] < key[v] end)
  g = huge
  for k = 1, math.min(C, #ix) do
    if y[ix[k]] < g then g = y[ix[k]] end end
  got[fold] = 100 * (1 - (g - ylo) / (ymu - ylo + 1e-32))
  x, y, n = {}, {}, 0 end

for line in io.lines() do
  local tag, rest = line:match("^(:%S+) ?(.*)$")
  if     tag == ":set"   then Set = rest
  elseif tag == ":names" then head(split(rest))
  elseif tag == ":mu"    then MU = split(rest)
  elseif tag == ":sd"    then SD = split(rest)
  elseif tag == ":fold"  then report(); fold = tonumber(rest)
  elseif tag == ":t"     then t = tonumber(rest)
  elseif not tag and line ~= "" then
    n = n + 1; x[n] = split(line) end end
report()
local s = {}
for f = 1, fold do s[#s+1] = ("%.1f"):format(got[f] or 0) end
print("%folds " .. Set .. " a.knn " .. table.concat(s, " "))
