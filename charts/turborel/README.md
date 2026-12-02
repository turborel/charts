# turborel

Turborel, the relational database, served by turboreld on Kubernetes.
The chart runs one StatefulSet, its database on a volume of its own, and
a Service clients connect to on port 7422, over TLS by default.

The chart needs two things made first, the owner's Secret and the
server's certificate. Then it installs.

```
kubectl create namespace turborel
kubectl --namespace turborel create secret generic turborel-owner \
  --from-literal=username=ann --from-literal=password='a long password'
kubectl --namespace turborel create secret tls turborel-tls \
  --cert=server.crt --key=server.key
helm repo add turborel https://charts.turborel.com
helm repo update
helm install turborel turborel/turborel --namespace turborel \
  --set auth.existingSecret=turborel-owner --set tls.existingSecret=turborel-tls
```

The image is `ghcr.io/turborel/turborel` at the chart's `appVersion`,
`nightly`, holding both the server and the command-line client. That tag
moves with each build, so it is pulled `Always`, and a node never runs an
older nightly it holds. Set `image.tag` to a tested commit tag when you
need a fixed build, one whose turboreld takes `--owner` with `--dir` and
`--password-file`.

## The owner

`auth.existingSecret` is required, and the chart refuses to render
without it. It names a Secret with the keys `username` and `password`,
the shape the operator's `ownerSecret` has, so one Secret serves both
and a database moves between them. Write the username with no line end
after it, as `--from-literal` does. The chart never makes a password,
since one made would change on each upgrade and stay in the release
history.

The password is mounted read-only at `/etc/turborel/owner/password` with
mode 0400, and the pod's `fsGroup` makes it readable by the server's
group and no one else. turboreld reads it by `--password-file`, and
refuses a file others may read. The username reaches `--owner` from the
Secret through an environment variable, so it is not in the chart's
values or the release history either.

As the server first starts over an empty volume, it makes the owner the
database's first user. A database that has an owner keeps it, and the
server logs `owner_kept` as it starts, so a restarted or upgraded pod
starts as before. A change of the Secret then changes nothing. Change
the owner by `ALTER DATABASE OWNER TO` and passwords by `ALTER USER`, in
SQL.

## TLS

TLS is on by default, as `SERVER.TLS=REQUIRED`, since turboreld takes a
password over TCP only through TLS. The certificate comes from one of
two places, and the chart refuses to render with TLS on and neither
given, or with both.

- `tls.existingSecret` names a Secret of type `kubernetes.io/tls`, with
  `tls.crt` and `tls.key`, as the operator's TLS Secret has.
- `tls.certManager.issuerRef` names a cert-manager Issuer or
  ClusterIssuer. The chart then makes a Certificate for the Service's
  DNS names, from the short name to the one ending in `clusterDomain`,
  and those `tls.certManager.dnsNames` adds. cert-manager keeps it in a
  Secret named for the release's full name with `-tls` after it.

The files are mounted read-only at `/etc/turborel/tls`, the operator's
paths too. A client trusts the authority that signed the certificate,
and checks the name it connects by against it.

```
kubectl --namespace turborel port-forward svc/turborel 7422:7422
turborel --host 127.0.0.1 --port 7422 --tls ca.pem \
  --server-name turborel.turborel.svc --user ann --password
```

### Rotating the certificate

turboreld reads its certificate and key as it starts, and again on
SIGHUP. The chart cannot send a signal, and a renewed Secret reaches the
mounted files without one, so the server goes on with the certificate it
read until the pod restarts. The chart does not restart it on its own,
since a pod restarted whenever a Secret changes would drop its
connections at times no one chose.

So after a certificate is renewed, restart the pod.

```
kubectl --namespace turborel rollout restart statefulset/turborel
```

cert-manager renews a certificate when a third of its life is left, by
default, so a restart within that time is in time. A reloader that
restarts pods when a Secret changes does the same on its own, given the
annotation it reads in `podAnnotations`.

### TLS off

`tls.enabled: false` serves plain TCP, and is taken only when set. Then
turboreld takes no password over TCP, and SCRAM over plain TCP stays
off, as the chart sets `SERVER.SCRAM_WITHOUT_TLS=OFF`. So no client of
the pod's network can log in by password, and a mesh that ends TLS in
front of the pod does not change that, as turboreld still sees plain
TCP. Client certificates need TLS on, with `SERVER.TLS_CLIENT_CA` in
`settings`. Turn TLS off only where clients reach the server another
way, as over a Unix socket that `SERVER.SOCKET` names in `settings`,
inside the pod.

The settings the chart sets from `tls`, `SERVER.TLS`,
`SERVER.TLS_CERTIFICATE`, `SERVER.TLS_KEY` and
`SERVER.SCRAM_WITHOUT_TLS`, are refused in `settings`.

## Values

| Value | Default | Meaning |
|---|---|---|
| `image.repository` | `ghcr.io/turborel/turborel` | the published Turborel image |
| `image.tag` | `""` | its tag; empty takes `nightly`, the chart's `appVersion` |
| `image.pullPolicy` | `Always` | as `nightly` moves |
| `imagePullSecrets` | `[]` | |
| `auth.existingSecret` | `""`, required | the Secret of the owner's `username` and `password` |
| `tls.enabled` | `true` | serve TLS, as `SERVER.TLS=REQUIRED` |
| `tls.existingSecret` | `""` | a `kubernetes.io/tls` Secret of the server's certificate |
| `tls.certManager.issuerRef` | `{}` | a cert-manager issuer to make the certificate by, in place of `tls.existingSecret` |
| `tls.certManager.dnsNames` | `[]` | more DNS names for that certificate |
| `clusterDomain` | `cluster.local` | the cluster's DNS domain, in the certificate's longest name |
| `settings` | `{}` | the server's settings, each passed as `--set NAME=VALUE` and kept with the database |
| `persistence.size` | `10Gi` | the volume the database is kept on |
| `persistence.storageClassName` | `""` | its StorageClass; empty takes the cluster's default |
| `persistence.accessModes` | `[ReadWriteOnce]` | |
| `service.type` | `ClusterIP` | |
| `service.port` | `7422` | the port clients connect to; the server's own stays 7422 |
| `service.annotations` | `{}` | |
| `serviceAccount.create` | `true` | |
| `serviceAccount.name` | `""` | empty takes the release's full name |
| `serviceAccount.annotations` | `{}` | |
| `resources` | `{}` | |
| `terminationGracePeriodSeconds` | `60` | the server lets statements finish for `SERVER.SHUTDOWN_TIMEOUT_MS` first |
| `podSecurityContext` | runs as 65532 with `fsGroup` 65532, seccomp `RuntimeDefault` | |
| `securityContext` | no privilege escalation, read-only root, no capabilities | |
| `podAnnotations`, `podLabels` | `{}` | |
| `nodeSelector`, `tolerations`, `affinity` | none | |

## What it leaves to you

The chart runs one server. Replication (`REPLICATION.MEMBERS`, port
7423), encryption keys (`--keys`) and backups are the manual's, and are
set up with a kustomize patch or a values file over this chart rather
than parameters of it.
