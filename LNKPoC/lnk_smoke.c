// P0 smoke test: call into OpenSSL, curl and zlib so the linker must resolve
// every symbol they need. If this links and runs, the static libs are usable.
#include <stdio.h>
#include <string.h>

#include <openssl/ssl.h>
#include <openssl/err.h>
#include <openssl/evp.h>
#include <openssl/x509.h>
#include <curl/curl.h>
#include <zlib.h>

#include "lnk_smoke.h"

const char *lnk_smoke_run(void);
static char g_result[512];

const char *lnk_smoke_run(void)
{
	/* --- OpenSSL: build a TLS context and hash some bytes --- */
	const char *ssl_ver = OpenSSL_version(OPENSSL_VERSION);
	unsigned char digest[EVP_MAX_MD_SIZE];
	unsigned int digest_len = 0;

	EVP_MD_CTX *md = EVP_MD_CTX_new();
	if (md && EVP_DigestInit_ex(md, EVP_sha256(), NULL) == 1) {
		EVP_DigestUpdate(md, "yozora-free", 11);
		EVP_DigestFinal_ex(md, digest, &digest_len);
	}
	if (md)
		EVP_MD_CTX_free(md);

	SSL_CTX *ctx = SSL_CTX_new(TLS_client_method());
	const char *tls_ok = ctx ? "ctx-ok" : "ctx-fail";
	if (ctx)
		SSL_CTX_free(ctx);

	/* --- curl: must report a version, and must have TLS compiled in --- */
	curl_version_info_data *cv = curl_version_info(CURLVERSION_NOW);
	const char *curl_ver = (cv && cv->version) ? cv->version : "?";
	const char *curl_ssl = (cv && cv->ssl_version) ? cv->ssl_version : "none";

	/* --- zlib: compress and check the roundtrip --- */
	char src[] = "legacy-network-kit-p0";
	unsigned char zip[128];
	uLongf zip_len = sizeof(zip);
	int zrc = compress2(zip, &zip_len, (const Bytef *)src, (uLong)strlen(src), 6);

	char unzip[128];
	uLongf unzip_len = sizeof(unzip);
	int urc = uncompress((Bytef *)unzip, &unzip_len, zip, zip_len);

	int zlib_ok = (zrc == Z_OK && urc == Z_OK && unzip_len == strlen(src)
		&& memcmp(unzip, src, strlen(src)) == 0);

	snprintf(g_result, sizeof(g_result),
		"OpenSSL: %s\nTLS ctx: %s\nSHA256 len: %u\ncurl: %s\ncurl ssl: %s\nzlib: %d -> %s (zdict=%d/%lu)",
		ssl_ver, tls_ok, digest_len, curl_ver, curl_ssl,
		zlib_ok, zlib_ok ? "OK" : "FAIL", zrc, (unsigned long)unzip_len);

	return g_result;
}
