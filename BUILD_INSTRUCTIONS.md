# socat Static Binary Build Instructions

This document describes how to build statically linked socat binaries with and without OpenSSL support.

## Prerequisites

- Ubuntu/Debian-based Linux system
- Build tools: `build-essential`, `gcc`, `make`, `perl`
- Internet access to download source packages

## Build Environment

```bash
# Install build dependencies
sudo apt-get update && sudo apt-get install -y build-essential wget perl

# Create working directory
mkdir -p /home/ubuntu/projects/test46_socat
cd /home/ubuntu/projects/test46_socat
```

## Source Packages

Download the following source packages:

```bash
# socat 1.7.4.4
wget http://www.dest-unreach.org/socat/download/socat-1.7.4.4.tar.gz
tar -xzf socat-1.7.4.4.tar.gz

# OpenSSL 1.1.1w (required for OpenSSL support - OpenSSL 3.x has API incompatibilities)
wget https://www.openssl.org/source/openssl-1.1.1w.tar.gz
tar -xzf openssl-1.1.1w.tar.gz
```

## Building OpenSSL 1.1.1w (Static Libraries)

OpenSSL 1.1.1w is used because socat 1.7.4.4 has compatibility issues with OpenSSL 3.x APIs (DH_new, EC_KEY_new_by_curve_name, etc.).

```bash
cd /home/ubuntu/projects/test46_socat/openssl-1.1.1w

# Configure for static build
./Configure linux-x86_64 no-shared no-tests --prefix=/home/ubuntu/projects/test46_socat/openssl-1.1.1w-static

# Build
make -j$(nproc)

# Verify static libraries were created
ls -la libcrypto.a libssl.a
# Expected: libcrypto.a (~5.8MB), libssl.a (~1.1MB)
```

## Building socat WITH OpenSSL Support

```bash
cd /home/ubuntu/projects/test46_socat/socat-1.7.4.4

# Clean any previous builds
make clean

# Configure with static linking and OpenSSL
CPPFLAGS="-I/home/ubuntu/projects/test46_socat/openssl-1.1.1w/include" \
LDFLAGS="-static -L/home/ubuntu/projects/test46_socat/openssl-1.1.1w" \
CFLAGS="-static" \
./configure

# Verify OpenSSL was detected
grep WITH_OPENSSL config.h
# Should show: #define WITH_OPENSSL 1

# Build
make -j$(nproc)

# Verify the binary
file socat
# Should show: ELF 64-bit LSB executable, x86-64, version 1 (GNU/Linux), statically linked

./socat -V | grep WITH_OPENSSL
# Should show: #define WITH_OPENSSL 1

# Copy to final location
cp socat /home/ubuntu/projects/test46_socat/bin/socat-with-openssl
```

## Building socat WITHOUT OpenSSL Support

```bash
cd /home/ubuntu/projects/test46_socat/socat-1.7.4.4

# Clean previous build
make clean

# Configure with static linking, disable OpenSSL
CFLAGS="-static" LDFLAGS="-static" \
./configure --disable-openssl

# Verify OpenSSL is disabled
grep WITH_OPENSSL config.h
# Should show: #undef WITH_OPENSSL

# Build
make -j$(nproc)

# Verify the binary
file socat
# Should show: ELF 64-bit LSB executable, x86-64, version 1 (GNU/Linux), statically linked

./socat -V | grep WITH_OPENSSL
# Should show: #undef WITH_OPENSSL

# Copy to final location
cp socat /home/ubuntu/projects/test46_socat/bin/socat-without-openssl
```

## Testing the Binaries

### Test Non-OpenSSL Version (Basic TCP)

```bash
# Start server in background
cd /home/ubuntu/projects/test46_socat
nohup ./bin/socat-without-openssl TCP-LISTEN:12345,reuseaddr,fork EXEC:cat > /tmp/test_no_ssl.log 2>&1 &
sleep 0.5

# Test client
echo "Hello No SSL" | ./bin/socat-without-openssl - TCP:127.0.0.1:12345

# Check server log
cat /tmp/test_no_ssl.log

# Cleanup
pkill -f "socat TCP-LISTEN:12345"
```

Expected output: `Hello No SSL`

### Test OpenSSL Version (SSL/TLS)

First, generate a test certificate:

```bash
cd /home/ubuntu/projects/test46_socat/socat-1.7.4.4
OPENSSL_CONF=/home/ubuntu/projects/test46_socat/openssl-1.1.1w/apps/openssl.cnf \
/home/ubuntu/projects/test46_socat/openssl-1.1.1w/apps/openssl req -x509 -newkey rsa:2048 -keyout key.pem -out cert.pem -days 1 -nodes -subj "/CN=localhost"
cat cert.pem key.pem > server.pem
```

Then test:

```bash
cd /home/ubuntu/projects/test46_socat
nohup ./bin/socat-with-openssl OPENSSL-LISTEN:12346,reuseaddr,cert=socat-1.7.4.4/server.pem,verify=0,fork EXEC:cat > /tmp/test_ssl.log 2>&1 &
sleep 0.5

echo "Hello SSL" | ./bin/socat-with-openssl - OPENSSL:127.0.0.1:12346,verify=0

cat /tmp/test_ssl.log
pkill -f "socat OPENSSL-LISTEN"
```

Expected output: `Hello SSL`

## Binary Details

| Binary | Size | OpenSSL Support | Static Linking |
|--------|------|-----------------|----------------|
| socat-with-openssl | ~5.0 MB | Yes | Yes |
| socat-without-openssl | ~1.7 MB | No | Yes |

## Feature Comparison

### socat-with-openssl features:
```
#define WITH_STDIO 1
#define WITH_FDNUM 1
#define WITH_FILE 1
#define WITH_CREAT 1
#define WITH_GOPEN 1
#define WITH_TERMIOS 1
#define WITH_PIPE 1
#define WITH_UNIX 1
#define WITH_ABSTRACT_UNIXSOCKET 1
#define WITH_IP4 1
#define WITH_IP6 1
#define WITH_RAWIP 1
#define WITH_GENERICSOCKET 1
#define WITH_INTERFACE 1
#define WITH_TCP 1
#define WITH_UDP 1
#define WITH_SCTP 1
#define WITH_LISTEN 1
#define WITH_SOCKS4 1
#define WITH_SOCKS4A 1
#define WITH_VSOCK 1
#define WITH_PROXY 1
#define WITH_SYSTEM 1
#define WITH_EXEC 1
#define WITH_TUN 1
#define WITH_PTY 1
#define WITH_OPENSSL 1
#define WITH_SYCLS 1
#define WITH_FILAN 1
#define WITH_RETRY 1
```

### socat-without-openssl features:
Same as above but:
```
#undef WITH_OPENSSL
```

## Known Warnings (Expected)

During static linking, you will see warnings like:
```
/usr/bin/x86_64-linux-gnu-ld.bfd: sycls.o: in function `Getaddrinfo':
warning: Using 'getaddrinfo' in statically linked applications requires at runtime the shared libraries from the glibc version used for linking
```

These are **expected and normal** for statically linked binaries that use glibc's NSS (Name Service Switch) functions. The binaries will work correctly on systems with compatible glibc versions.

## Troubleshooting

### OpenSSL not detected during configure
- Ensure OpenSSL was built with `no-shared` flag
- Check that `libcrypto.a` and `libssl.a` exist in the OpenSSL build directory
- Verify CPPFLAGS and LDFLAGS point to correct directories

### Build fails with OpenSSL 3.x API errors
- Use OpenSSL 1.1.1w instead (as documented above)
- socat 1.7.4.4 is not compatible with OpenSSL 3.x APIs

### Binary not statically linked
- Ensure `-static` is in both CFLAGS and LDFLAGS
- Check that no shared libraries are being pulled in: `ldd socat` should return "not a dynamic executable"

## Reproducibility Checklist

- [ ] Download socat-1.7.4.4.tar.gz
- [ ] Download openssl-1.1.1w.tar.gz
- [ ] Build OpenSSL 1.1.1w with `no-shared`
- [ ] Build socat with OpenSSL: `CPPFLAGS="-I..." LDFLAGS="-static -L..." CFLAGS="-static" ./configure && make`
- [ ] Build socat without OpenSSL: `CFLAGS="-static" LDFLAGS="-static" ./configure --disable-openssl && make`
- [ ] Verify both binaries are statically linked with `file` command
- [ ] Verify OpenSSL support with `./socat -V | grep WITH_OPENSSL`
- [ ] Test TCP functionality on both binaries
- [ ] Test SSL functionality on OpenSSL-enabled binary

## File Locations After Build

```
/home/ubuntu/projects/test46_socat/
├── bin/
│   ├── socat-with-openssl      # ~5.0 MB, statically linked, with OpenSSL
│   └── socat-without-openssl   # ~1.7 MB, statically linked, without OpenSSL
├── openssl-1.1.1w/             # OpenSSL source and static libraries
├── openssl-1.1.1w-static/      # OpenSSL install prefix (optional)
└── socat-1.7.4.4/              # socat source and build directory
```