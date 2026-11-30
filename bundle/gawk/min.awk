# usage: gawk -f min.awk [Seed=1 Test=.25 M=2 K=1] file.csv
# The whole loop in one file: shuffle the rows, learn the first
# (1-Test) of them, guess the rest, print the abcd table.  Numeric
# columns get a gaussian, symbolic ones get counts.  No pipeline and
# no blank line, so no global model state either: every array below
# is a local of run(), passed to whoever needs it.
BEGIN    { Seed=1          # srand seed, so a run is reproducible
           Test=.25        # the last quarter of the rows is held out
           M=2             # m-estimate: prior weight for a rare cell
           K=1 }           # k-estimate: prior weight for a rare class
BEGIN    { FS="[ \t]*,[ \t]*"   # the raw file may pad its commas
           OFS="," }       # and $0=rows[i] rebuilds the record with it
FNR==1   { srand(Seed); run() }   # not BEGIN: knobs land after BEGIN

function run(   rows,num,klass,n,cut,i,seen,cnt,gau,got,want,hit) {
  delete rows                          # types it an array, not a scalar
  klass = head(num)                    # the header is still in $0
  while ((getline) > 0)
    if (!empty()) rows[length(rows)+1] = $0
  shuffle(rows)
  n   = length(rows)
  cut = n - int(n * Test)              # learn up to here, guess after
  for(i=1; i<=n; i++) { $0 = rows[i]
    if (i <= cut) learn(klass, num, seen, cnt, gau)
    else tally(liked(klass,num,seen,cnt,gau), $klass, got,want,hit) }
  report(n-cut, got, want, hit) }

function head(num,   c,klass) {         # num[c]: the numeric columns
  for(c=1; c<=NF; c++)                  # ends ! : the class column
    if ($c ~ /!$/) klass = c            # ends X : a column to ignore
    else if ($c !~ /[X+-]$/ && $c ~ /^[A-Z]/) num[c]
  return klass }

function learn(klass,num,seen,cnt,gau,   c) {
  seen[$klass]++                        # seen[h]: the rows of a class
  for(c=1; c<=NF; c++) {                # gau[h][c]: n,mu,m2 of a cell
    if (c == klass || $c == "?") continue    # cnt[h][c][v]: its counts
    if (c in num) welford(gau[$klass][c], $c)
    else cnt[$klass][c][$c]++ } }

function tally(guess,actual,got,want,hit) {      # one guess, scored
  got[guess]++; want[actual]++; hit[guess] += guess == actual }

#-- below here, nothing touches the model ----------------------------

function liked(klass,num,seen,cnt,gau,   h,rows,v,best,out) {
  for(h in seen) rows += seen[h]        # the training rows, now all in
  for(h in seen) { v = like(h, rows, klass, num, seen, cnt, gau)
    if (out == "" || v > best) { best = v; out = h } }
  return out }                          # out=="": a class named 0 is

                                        # false, so !out would skip it
function like(h,rows,klass,num,seen,cnt,gau,   c,p,out) {
  p   = (seen[h] + K) / (rows + K*length(seen))
  out = log(p)
  for(c=1; c<=NF; c++) {
    if (c == klass || $c == "?") continue
    out += (c in num) ? log(gauss($c, gau[h][c]) + 1E-32) \
                      : log((cnt[h][c][$c] + M*p) / (seen[h] + M)) }
  return out }

function gauss(v,g,   s,z) {            # a column with no spread, or
  s = g["n"] < 2 ? 0 : sqrt(g["m2"]/(g["n"]-1))     # one this class
  if (s <= 0) return 1                  # never saw, casts no vote
  z = (v - g["mu"])/s
  return exp(-z*z/2) / (s * 2.5066282746310002) }   # sqrt(2 pi)

function welford(g,v,   d) {            # fold one cell into mu and m2
  g["n"]++
  d        = v - g["mu"]
  g["mu"] += d/g["n"]
  g["m2"] += d*(v - g["mu"]) }

function report(n,got,want,hit,   x,tn,fn,fp,tp,s) {
  s = "sort -t, -k9nr"                  # close it: END would flush all
  print "   n,  tn,  fn,  fp,  tp, acc, pre,  pf,  pd, class"
  for(x in want) {
    tp = hit[x]
    fp = got[x]-tp
    fn = want[x]-tp
    tn = n-fn-fp-tp
    printf "%4d,%4d,%4d,%4d,%4d,%4d,%4d,%4d,%4d, %s\n",
      want[x],tn,fn,fp,tp, pc(tn+tp,n), pc(tp,fp+tp), pc(fp,tn+fp),
      pc(tp,fn+tp), x | s }
  close(s) }

function pc(x,y) { return y ? 100*x/y : 0 }

function shuffle(rows,   i,j,t) {
  for(i=length(rows); i>1; i--) {
    j=int(rand()*i)+1; t=rows[i]; rows[i]=rows[j]; rows[j]=t }}

function empty() {                      # a whole-line comment, or blank
  if ($0 ~ /^[[:space:]]*#/) return 1
  gsub(/^[[:space:]]+|[[:space:]]+$/,"")
  $1=$1
  return $0=="" }
