#!/bin/bash
# Build script for statically linked socat binaries (with and without OpenSSL)
# Assumes tarballs are already present in the working directory

set -euo pipefail

# Configuration
WORK_DIR="/home/ubuntu/projects/test46_socat"
SOCAT_VERSION="1.7.4.4"
OPENSSL_VERSION="1.1.1w"
NCPU=$(nproc)

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

log_info() { echo -e "${GREEN}[INFO]${NC} $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*"; }

# Check prerequisites
check_prerequisites() {
    log_info "Checking prerequisites..."
    for cmd in gcc make perl tar; do
        if ! command -v "$cmd" &>/dev/null; then
            log_error "Required command '$cmd' not found"
            exit 1
        fi
    done
    
    # Check tarballs exist
    for tarball in "socat-${SOCAT_VERSION}.tar.gz" "openssl-${OPENSSL_VERSION}.tar.gz"; do
        if [[ ! -f "${WORK_DIR}/${tarball}" ]]; then
            log_error "Tarball not found: ${WORK_DIR}/${tarball}"
            exit 1
        fi
    done
    log_info "Prerequisites OK"
}

# Extract sources
extract_sources() {
    log_info "Extracting sources..."
    cd "${WORK_DIR}"
    
    if [[ ! -d "socat-${SOCAT_VERSION}" ]]; then
        tar -xzf "socat-${SOCAT_VERSION}.tar.gz"
    else
        log_warn "socat-${SOCAT_VERSION} already extracted, skipping"
    fi
    
    if [[ ! -d "openssl-${OPENSSL_VERSION}" ]]; then
        tar -xzf "openssl-${OPENSSL_VERSION}.tar.gz"
    else
        log_warn "openssl-${OPENSSL_VERSION} already extracted, skipping"
    fi
}

# Build OpenSSL static libraries
build_openssl() {
    log_info "Building OpenSSL ${OPENSSL_VERSION} (static)..."
    cd "${WORK_DIR}/openssl-${OPENSSL_VERSION}"
    
    # Clean if Makefile exists
    if [[ -f Makefile ]]; then
        make clean >/dev/null 2>&1 || true
    fi
    
    # Configure
    ./Configure linux-x86_64 no-shared no-tests \
        --prefix="${WORK_DIR}/openssl-${OPENSSL_VERSION}-static" \
        >/dev/null 2>&1
    
    # Build
    make -j"${NCPU}" >/dev/null 2>&1
    
    # Verify libraries
    if [[ ! -f libcrypto.a || ! -f libssl.a ]]; then
        log_error "OpenSSL static libraries not found"
        exit 1
    fi
    
    log_info "OpenSSL build complete: libcrypto.a ($(du -h libcrypto.a | cut -f1)), libssl.a ($(du -h libssl.a | cut -f1))"
}

# Build socat with OpenSSL
build_socat_with_openssl() {
    log_info "Building socat WITH OpenSSL support..."
    cd "${WORK_DIR}/socat-${SOCAT_VERSION}"
    
    make clean >/dev/null 2>&1 || true
    
    CPPFLAGS="-I${WORK_DIR}/openssl-${OPENSSL_VERSION}/include" \
    LDFLAGS="-static -L${WORK_DIR}/openssl-${OPENSSL_VERSION}" \
    CFLAGS="-static" \
    ./configure >/dev/null 2>&1
    
    # Verify OpenSSL detected
    if ! grep -q "^#define WITH_OPENSSL 1$" config.h; then
        log_error "OpenSSL not detected in config.h"
        grep WITH_OPENSSL config.h
        exit 1
    fi
    
    make -j"${NCPU}" >/dev/null 2>&1
    
    # Verify binary
    if [[ ! -f socat ]]; then
        log_error "socat binary not created"
        exit 1
    fi
    
    if ! file socat | grep -q "statically linked"; then
        log_error "socat is not statically linked"
        file socat
        exit 1
    fi
    
    cp socat "${WORK_DIR}/bin/socat-with-openssl"
    log_info "socat-with-openssl built: $(du -h socat | cut -f1)"
}

# Build socat without OpenSSL
build_socat_without_openssl() {
    log_info "Building socat WITHOUT OpenSSL support..."
    cd "${WORK_DIR}/socat-${SOCAT_VERSION}"
    
    make clean >/dev/null 2>&1 || true
    
    CFLAGS="-static" LDFLAGS="-static" \
    ./configure --disable-openssl >/dev/null 2>&1
    
    # Verify OpenSSL disabled
    if ! grep -q "^#undef WITH_OPENSSL$" config.h; then
        log_error "OpenSSL not disabled in config.h"
        grep WITH_OPENSSL config.h
        exit 1
    fi
    
    make -j"${NCPU}" >/dev/null 2>&1
    
    # Verify binary
    if [[ ! -f socat ]]; then
        log_error "socat binary not created"
        exit 1
    fi
    
    if ! file socat | grep -q "statically linked"; then
        log_error "socat is not statically linked"
        file socat
        exit 1
    fi
    
    cp socat "${WORK_DIR}/bin/socat-without-openssl"
    log_info "socat-without-openssl built: $(du -h socat | cut -f1)"
}

# Test binaries
test_binaries() {
    log_info "Testing binaries..."
    cd "${WORK_DIR}"
    
    mkdir -p bin
    
    # Generate test certificate for OpenSSL tests
    cd "${WORK_DIR}/socat-${SOCAT_VERSION}"
    OPENSSL_CONF="${WORK_DIR}/openssl-${OPENSSL_VERSION}/apps/openssl.cnf" \
    "${WORK_DIR}/openssl-${OPENSSL_VERSION}/apps/openssl" req -x509 -newkey rsa:2048 \
        -keyout key.pem -out cert.pem -days 1 -nodes -subj "/CN=localhost" >/dev/null 2>&1
    cat cert.pem key.pem > server.pem
    
    # Test non-OpenSSL version
    log_info "  Testing socat-without-openssl (TCP)..."
    cd "${WORK_DIR}"
    nohup ./bin/socat-without-openssl TCP-LISTEN:12345,reuseaddr,fork EXEC:cat > /tmp/test_no_ssl.log 2>&1 &
    sleep 0.5
    if ! echo "Test No SSL" | ./bin/socat-without-openssl - TCP:127.0.0.1:12345 >/dev/null 2>&1; then
        log_error "Non-OpenSSL test failed"
        cat /tmp/test_no_ssl.log
        exit 1
    fi
    pkill -f "socat TCP-LISTEN:12345" 2>/dev/null || true
    sleep 0.2
    log_info "  Non-OpenSSL test: PASSED"
    
    # Test OpenSSL version
    log_info "  Testing socat-with-openssl (SSL/TLS)..."
    nohup ./bin/socat-with-openssl OPENSSL-LISTEN:12346,reuseaddr,cert=socat-${SOCAT_VERSION}/server.pem,verify=0,fork EXEC:cat > /tmp/test_ssl.log 2>&1 &
    sleep 0.5
    if ! echo "Test SSL" | ./bin/socat-with-openssl - OPENSSL:127.0.0.1:12346,verify=0 >/dev/null 2>&1; then
        log_error "OpenSSL test failed"
        cat /tmp/test_ssl.log
        exit 1
    fi
    pkill -f "socat OPENSSL-LISTEN" 2>/dev/null || true
    sleep 0.2
    log_info "  OpenSSL test: PASSED"
}

# Print summary
print_summary() {
    echo
    log_info "=== BUILD COMPLETE ==="
    echo
    echo "Binaries created in ${WORK_DIR}/bin/:"
    ls -lh "${WORK_DIR}/bin/"
    echo
    echo "Feature verification:"
    echo "  With OpenSSL:"
    "${WORK_DIR}/bin/socat-with-openssl" -V | grep WITH_OPENSSL
    echo "  Without OpenSSL:"
    "${WORK_DIR}/bin/socat-without-openssl" -V | grep WITH_OPENSSL
    echo
    echo "Static linking verification:"
    file "${WORK_DIR}/bin/socat-with-openssl" | grep -o "statically linked"
    file "${WORK_DIR}/bin/socat-without-openssl" | grep -o "statically linked"
    echo
    log_info "All done! Binaries are ready to use."
}

# Main
main() {
    log_info "Starting socat static build (with and without OpenSSL)"
    echo "Work directory: ${WORK_DIR}"
    echo "socat version: ${SOCAT_VERSION}"
    echo "OpenSSL version: ${OPENSSL_VERSION}"
    echo "CPU cores: ${NCPU}"
    echo
    
    check_prerequisites
    extract_sources
    build_openssl
    build_socat_with_openssl
    build_socat_without_openssl
    test_binaries
    print_summary
}

main "$@"