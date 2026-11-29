# vim: set ts=2 sw=2 sts=2 et cc=75:
# usage: gawk -f xval.awk f.csv | gawk -f acq.awk [W=4 B=50 C=5]
# Active learning, arm acq:1nn. Per fold: warm-start W random
# labels; acquire B-C total by taking the pool row nearest the
# best centroid, furthest from the rest centroid (best = the
# sqrt(n) lowest-d2h labelled rows); rank the test rows by the
# d2h of their nearest labelled row; check the top C; score the
# best found 0..100 against the fold's min and mean d2h.
BEGIN { FS=","; W=4; B=50; C=5; P=256 }
/^:/  { if      (sub(/^:set /,""))   Set = $0
        else if (sub(/^:names /,"")) head()
        else if (sub(/^:mu /,""))    arr(MU)
        else if (sub(/^:sd /,""))    arr(SD)
        else if (sub(/^:fold /,"")) { report(); fold = $1 }
        else if (sub(/^:t /,""))     t = $1
        next }
      { n++
        for (c in Xc) x[n][c] = $c
        for (c in Yc) x[n][c] = $c }
END   { report()
        for (f=1; f<=fold; f++) s = s " " sprintf("%.1f", got[f])
        print "%folds " Set " a.knn" s }

function head(   c) {
  for (c=1; c<=NF; c++) if ($c !~ /^:|X$/)
    $c ~ /[-+!]$/ ? Yc[c] = ($c ~ /\+$/) : (Xc[c] = ($c~/^[A-Z]/)) }

function arr(a,   c) { for (c=1; c<=NF; c++) a[c] = $c }

function sq(z) {                           # the logistic squash
  z = z > 3 ? 3 : (z < -3 ? -3 : z)
  return 1 / (1 + exp(-1.7 * z)) }

function nrmT(c,v) { return sq((v-MU[c]) / (SD[c]+1E-32)) }
function nrmL(c,v) { return sq((v-mu[c]) / (sd[c]+1E-32)) }

function gap(c,a,b) {                      # x-gap by LABELLED stats
  if (a == "?" && b == "?") return 1
  if (!Xc[c])               return a != b  # syms; "?" never equal
  if (a == "?") { b = nrmL(c,b); return b > .5 ? b : 1-b }
  if (b == "?") { a = nrmL(c,a); return a > .5 ? a : 1-a }
  a = nrmL(c,a); b = nrmL(c,b)
  return a > b ? a-b : b-a }

function stats(   c,i,k,v) {               # labelled-set mu,sd per
  for (c in Xc) if (Xc[c]) {               # col: distx drifts with
    k = mu[c] = sd[c] = 0                  # the labels (tree.py
    for (i in lab) if (x[i][c] != "?") {   # norms by both.cols)
      k++; mu[c] += x[i][c]; sd[c] += x[i][c]^2 }
    if (k) { mu[c] /= k
             v = sd[c]/k - mu[c]^2; sd[c] = sqrt(v > 0 ? v : 0) } } }

function dst(i,m,   c,d,k) {               # row i to centroid m
  for (c in Xc) { d += gap(c, x[i][c], m[c])^2; k++ }
  return sqrt(d/k) }

function d2h(i,   c,d,k,g) {               # d2h by TABLE stats
  for (c in Yc) if (x[i][c] != "?") {
    g = Yc[c] - nrmT(c, x[i][c]); d += g*g; k++ }
  return sqrt(d / (k ? k : 1)) }

function mid(ids,m,   c,i,k,bst,cnt) {     # centroid of some rows
  delete m
  for (c in Xc)
    if (Xc[c]) {                           # nums: the mean
      k = m[c] = 0
      for (i in ids) if (x[i][c] != "?") { m[c] += x[i][c]; k++ }
      m[c] = k ? m[c]/k : "?" }
    else {                                 # syms: the mode
      delete cnt; bst = 0; m[c] = "?"
      for (i in ids) if (++cnt[x[i][c]] > bst) {
        bst = cnt[x[i][c]]; m[c] = x[i][c] } } }

function report(   i,j,nb,nl,ylo,ymu,b,r,bm,rm,best,pick,d,y,g,k,np,pl) {
  if (!n) return
  ylo = 1E32                               # fold floor and mean
  for (i=1; i<=n; i++) {
    y[i] = d2h(i); ymu += y[i]; if (y[i] < ylo) ylo = y[i] }
  ymu /= n
  np = n < P ? n : P                       # pool: P rows spread
  for (k=1; k<=np; k++) pl[k] = int((k-1)*n/np) + 1  # over ALL
  for (k=1; k<=W; k++) lab[pl[k]]          # rows (active.py pools
  nl = W                                   # train AND test alike)
  while (nl < B-C) {
    stats()                                # re-norm on the labels
    j = nsmall(lab, y, int(nl^.5))         # y of best/rest border
    delete b; delete r
    for (i in lab) y[i] <= j ? b[i] : r[i]
    mid(b, bm); mid(r, rm)
    best = -1E32; pick = 0
    for (k = W+1; k <= np; k++)
      if (!((i = pl[k]) in lab))
        if ((d = dst(i,rm) - dst(i,bm)) > best) { best=d; pick=i }
    if (!pick) break
    lab[pick]; nl++ }
  stats()                                  # final labelled norms
  g = 1E32                                 # 1nn-rank tests; top C
  for (k=1; k<=C; k++) {
    best = 1E32; pick = 0
    for (i = t+1; i <= n; i++) {
      if (i in done) continue
      d = 1E32; nn = 0                     # d2h of nearest label
      for (j in lab) if (dst2(i,j) < d) { d = dst2(i,j); nn = j }
      if (y[nn] < best || !pick) { best = y[nn]; pick = i } }
    done[pick]
    if (y[pick] < g) g = y[pick] }
  got[fold] = 100 * (1 - (g-ylo) / (ymu-ylo+1E-32))
  delete x; delete lab; delete done; n = 0 }

function dst2(i,j,   c,d,k) {              # row i to row j
  for (c in Xc) { d += gap(c, x[i][c], x[j][c])^2; k++ }
  return sqrt(d/k) }

function nsmall(ids,y,k,   i,m,a) {        # kth smallest y in ids
  for (i in ids) a[++m] = y[i]
  asort(a)
  return a[k < 1 ? 1 : (k > m ? m : k)] }
