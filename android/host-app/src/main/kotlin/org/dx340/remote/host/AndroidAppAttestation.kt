package org.dx340.remote.host

import android.content.Context
import android.content.pm.PackageManager
import org.bouncycastle.asn1.ASN1Boolean
import org.bouncycastle.asn1.ASN1Encodable
import org.bouncycastle.asn1.ASN1Enumerated
import org.bouncycastle.asn1.ASN1Integer
import org.bouncycastle.asn1.ASN1OctetString
import org.bouncycastle.asn1.ASN1Primitive
import org.bouncycastle.asn1.ASN1Sequence
import org.bouncycastle.asn1.ASN1Set
import org.bouncycastle.asn1.ASN1TaggedObject
import org.bouncycastle.asn1.BERTags
import org.dx340.remote.protocol.ApprovalTestProtocol
import org.dx340.remote.protocol.DirectApproval
import org.dx340.remote.protocol.InstallationRequest
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.security.cert.CertPathValidator
import java.security.cert.CertificateFactory
import java.security.cert.PKIXParameters
import java.security.cert.TrustAnchor
import java.security.cert.X509Certificate
import java.time.LocalDate
import java.util.Date

/** Pin Android's public hardware roots, never root material sent by a phone.
 * The only chain accepted is a hardware-issued leaf for this session, app and
 * signing identity. The PC issuer is deliberately outside this trust path. */
internal class AndroidAppAttestation internal constructor(
    private val roots: Set<String>,
    private val revoked: Set<String>,
    private val signer: ByteArray
) {
    companion object {
        private const val OID = "1.3.6.1.4.1.11129.2.1.17"
        private const val APPLICATION = "org.dx340.remote.controller"
        // SHA-256 of the RSA and EC SubjectPublicKeyInfo values from
        // https://android.googleapis.com/attestation/root (2026-12-30).
        internal val googleRoots = setOf(
            "feb2ea7551ee316ed4bb443c8293b884dbfdea40b603ee3e4f4a897e4580fbae",
            "3ee44512a1af2beb39c889490c60ea3f82e43f5d5a5532f5ab9419f676cd07ec"
        )
        internal val status by lazy {
            val lines = checkNotNull(AndroidAppAttestation::class.java.getResourceAsStream("/dap-attestation-status.txt"))
                .bufferedReader(Charsets.US_ASCII).use { it.readLines() }
            val serials = lines.drop(2).toSet()
            val pattern = Regex("[0-9a-f]{1,64}")
            require(serials.isNotEmpty() && serials.size == lines[1].toInt() && serials.size == lines.size - 2 &&
                serials.all(pattern::matches))
            LocalDate.parse(lines.first()) to serials
        }

        @Suppress("DEPRECATION")
        fun forPlayer(context: Context): AndroidAppAttestation {
            // Both Android apps are signed by the same development identity. A
            // differently signed phone must use the computer certificate flow.
            val info = context.packageManager.getPackageInfo(context.packageName,
                PackageManager.GET_SIGNING_CERTIFICATES).signingInfo
            val cert = checkNotNull(info).apkContentsSigners.single().toByteArray()
            return AndroidAppAttestation(googleRoots, status.second,
                java.security.MessageDigest.getInstance("SHA-256").digest(cert))
        }
    }

    fun verify(args: JSONObject, binding: ByteArray, now: Long, testOnly: Boolean = false) {
        require(binding.size == 32 && signer.size == 32)
        val input = args.getJSONArray("directChain")
        require(input.length() in 2..DirectApproval.MAX_CERTIFICATES)
        val factory = CertificateFactory.getInstance("X.509")
        var total = 0
        val time = Date(now)
        val chain = List(input.length()) { i ->
            val der = DirectApproval.decode(input.get(i) as String, 1..DirectApproval.MAX_CERT_BYTES)
            total += der.size
            require(total <= DirectApproval.MAX_CHAIN_BYTES)
            val stream = ByteArrayInputStream(der)
            val cert = factory.generateCertificate(stream) as X509Certificate
            require(stream.available() == 0 && der.contentEquals(cert.encoded))
            require(cert.serialNumber.signum() > 0 && cert.serialNumber.toString(16) !in revoked)
            cert.checkValidity(time)
            cert
        }
        val root = chain.last()
        require(InstallationRequest.fingerprint(root.publicKey.encoded) in roots)
        require(root.basicConstraints >= 0 && root.issuerX500Principal == root.subjectX500Principal)
        root.verify(root.publicKey)
        require(chain.toSet().size == chain.size)
        val params = PKIXParameters(setOf(TrustAnchor(root, null))).apply {
            date = time
            isRevocationEnabled = false // Offline Google status snapshot checked above for each certificate.
        }
        CertPathValidator.getInstance("PKIX").validate(factory.generateCertPath(chain.dropLast(1)), params)
        // Reject any chain where the first attestation from the trusted end
        // belongs to an ancestor. Never accept an appended attestation.
        require(chain.drop(1).none { it.getExtensionValue(OID) != null })
        val leaf = chain.first()
        require(leaf.basicConstraints < 0 && leaf.keyUsage?.getOrNull(0) == true)
        DirectApproval.verify(leaf.publicKey, binding, args.get("directProof") as String)
        val description = octets(parse(requireNotNull(leaf.getExtensionValue(OID))))
        checkDescription(description, binding, testOnly)
    }

    private fun parse(bytes: ByteArray): ASN1Primitive {
        require(bytes.size in 1..8192)
        val result = ASN1Primitive.fromByteArray(bytes)
        require(result.getEncoded("DER").contentEquals(bytes))
        return result
    }

    private fun sequence(item: ASN1Encodable, count: Int) =
        (item as ASN1Sequence).also { require(it.size() == count) }
    private fun octets(item: ASN1Encodable) = (item as ASN1OctetString).octets
    private fun number(item: ASN1Encodable) = (item as ASN1Integer).longValueExact()
    private fun level(item: ASN1Encodable) = (item as ASN1Enumerated).intValueExact()
    private fun fields(item: ASN1Encodable): Map<Int, ASN1Encodable> {
        val result = mutableMapOf<Int, ASN1Encodable>()
        for (field in item as ASN1Sequence) {
            val tagged = field as ASN1TaggedObject
            require(tagged.tagClass == BERTags.CONTEXT_SPECIFIC && tagged.isExplicit)
            require(result.put(tagged.tagNo, tagged.explicitBaseObject) == null)
        }
        return result
    }

    private fun checkDescription(der: ByteArray, binding: ByteArray, testOnly: Boolean) {
        val description = sequence(parse(der), 8)
        require(number(description.getObjectAt(0)) >= 3L)
        require(level(description.getObjectAt(1)) in 1..2 && level(description.getObjectAt(3)) in 1..2)
        require(octets(description.getObjectAt(4)).contentEquals(binding))
        val software = fields(description.getObjectAt(6))
        val hardware = fields(description.getObjectAt(7))
        // SIGN, EC, generated inside the TEE or StrongBox. Never accept a
        // software assertion of verified boot or an imported key.
        require((hardware.getValue(1) as ASN1Set).any { number(it) == 2L })
        require(number(hardware.getValue(2)) == 3L && number(hardware.getValue(702)) == 0L)
        require(600 !in software && 600 !in hardware && 704 !in software)
        val boot = sequence(hardware.getValue(704), 4)
        require((boot.getObjectAt(1) as ASN1Boolean).isTrue && level(boot.getObjectAt(2)) == 0)
        require(octets(boot.getObjectAt(0)).isNotEmpty() && octets(boot.getObjectAt(3)).isNotEmpty())
        require(709 !in hardware)
        val id = sequence(parse(octets(software.getValue(709))), 2)
        val pkg = sequence((id.getObjectAt(0) as ASN1Set).single(), 2)
        require(octets(pkg.getObjectAt(0)).contentEquals(APPLICATION.toByteArray(Charsets.UTF_8)))
        require(number(pkg.getObjectAt(1)) >=
            if (testOnly) ApprovalTestProtocol.MIN_VERSION else DirectApproval.MIN_ANDROID_VERSION)
        require(octets((id.getObjectAt(1) as ASN1Set).single()).contentEquals(signer))
    }
}
