# vim: set ts=2 sw=2 sts=2 et cc=75:
# usage: gawk -f xval.awk [Seed=1 M=5 N=2] f.csv | gawk -f acq.awk
# MxN cross-val as one stream. Once: :set :names :mu :sd. Then,
# per fold: ":fold k", ":t n", n train rows, then the test rows.
BEGIN  { FS=","; Seed=1; M=5; N=2 }
FNR==1 { nm = $0; for (c=1; c<=NF; c++) num[c] = $c ~ /^[A-Z]/
         next }
       { r[++n] = $0
         for (c=1; c<=NF; c++) if (num[c] && $c != "?") {
           cnt[c]++; s[c] += $c; s2[c] += $c * $c } }
END    { srand(Seed)
         print ":set "   FILENAME
         print ":names " nm
         for (c=1; c<=NF; c++) if (c in cnt) {
           mu[c] = s[c] / cnt[c]
           sd[c] = sqrt(s2[c]/cnt[c] - mu[c]^2) }
         print ":mu "    line(mu)
         print ":sd "    line(sd)
         for (j=1; j<=n; j++) ix[j] = j
         for (m=1; m<=M; m++) {
           for (j=n; j>1; j--) {                # Knuth shuffle
             k = int(rand()*j) + 1
             tmp = ix[j]; ix[j] = ix[k]; ix[k] = tmp }
           for (k=0; k<N; k++) {
             tn = 0; for (j=1; j<=n; j++) tn += j % N != k
             print ":fold " ++fold
             print ":t "    tn
             for (j=1; j<=n; j++) if (j % N != k) print r[ix[j]]
             for (j=1; j<=n; j++) if (j % N == k) print r[ix[j]]
           } } }

function line(a,   c,s) {                       # a[c] -> "v1,v2,.."
  for (c=1; c<=NF; c++) s = s (c>1 ? "," : "") (c in a ? a[c] : "")
  return s }
