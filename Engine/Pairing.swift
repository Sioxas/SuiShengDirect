import Foundation
import CryptoKit
import Security

private func hash(_ input:Data) -> Data { Data(SHA512.hash(data:input)) }
private func byte(_ number:UInt8) ->Data {Data([number])}
private func tlv(_ fields:[(UInt8,Data)]) -> Data {
    var out=Data()
    for (id,value) in fields {
        for offset in stride(from:0,to:value.count,by:255) {
            let part=value.dropFirst(offset).prefix(255)
            out.append(contentsOf:[id,UInt8(part.count)])
            out.append(part)
        }
    }
    return out
}
private struct Fields {
    var values=[UInt8:Data]()
    init(_ raw:Data) throws {
        var bytes=raw[...]
        while bytes.count>=2 {
            let key=bytes.removeFirst(), n=Int(bytes.removeFirst())
            guard n<=bytes.count else {throw Failure("配对数据截断")}
            values[key,default:Data()].append(bytes.prefix(n))
            bytes=bytes.dropFirst(n)
        }
        if let error=values[7]?.first {throw Failure("配对被拒绝 \(error)")}
    }
    func get(_ key:UInt8) throws ->Data {
        guard let v=values[key],!v.isEmpty else {throw Failure("缺少配对字段 \(key)")}
        return v
    }
}

struct PairRecord:Codable {
    let id, seed, receiverID, receiverKey:Data
    private static var query:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"local.airlyrics.direct",kSecAttrAccount as String:"AirPlay.local"]
    }
    static func load() -> PairRecord? {
        var q=query
        q[kSecReturnData as String]=true
        var obj:CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&obj)==errSecSuccess,let data=obj as? Data else {return nil}
        return try? JSONDecoder().decode(Self.self,from:data)
    }
    func store() throws {
        var attrs=[String:Any]()
        attrs[kSecValueData as String]=try JSONEncoder().encode(self)
        attrs[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let code=SecItemAdd(Self.query.merging(attrs){$1} as CFDictionary,nil)
        if code==errSecDuplicateItem {
            guard SecItemUpdate(Self.query as CFDictionary,attrs as CFDictionary)==0 else {throw Failure("钥匙串更新失败")}
        } else if code != errSecSuccess {throw Failure("钥匙串 \(code)")}
    }
}

private func seal(_ data:Data,_ key:SymmetricKey,_ label:String) throws ->Data {
    let nonce=try ChaChaPoly.Nonce(data:Data(repeating:0,count:4)+Data(label))
    let box=try ChaChaPoly.seal(data,using:key,nonce:nonce)
    return box.ciphertext+box.tag
}
private func openBox(_ data:Data,_ key:SymmetricKey,_ label:String) throws ->Data {
    let box=try ChaChaPoly.SealedBox(combined:Data(repeating:0,count:4)+Data(label)+data)
    return try ChaChaPoly.open(box,using:key)
}

extension Wire {
    // Standard HomeKit Pair Setup, 3072-bit SRP with SHA512. A transient
    // session is only used by speakers that do not require a persistent PIN.
    func setupPair(pin:(() throws -> String)?=nil) throws ->(Data,PairRecord?) {
        let version=pin==nil ? 4:3
        func exchange(_ seq:UInt8,_ fields:[(UInt8,Data)]) throws ->Fields {
            let result=try Fields(request("POST","/pair-setup",body:tlv([(6,byte(seq))]+fields),hkp:version))
            guard try result.get(6)==byte(seq+1) else {throw Failure("配对顺序错误")}
            return result
        }
        _=try request("POST","/pair-pin-start",hkp:version)
        let challenge=try exchange(1,pin==nil ? [(UInt8(0),byte(0)),(UInt8(19),byte(16))]:[(UInt8(0),byte(0))])
        let salt=try challenge.get(2), b=try challenge.get(3)
        guard salt.count==16,b.count<=384 else {throw Failure("配对响应异常")}
        let pinValue=try pin?() ?? "3939"
        let n=BigUInt("FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3BE39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF6955817183995497CEA956AE515D2261898FA051015728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200CBBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF",radix:16)!
        let g=BigUInt(5)
        let a=BigUInt(Curve25519.Signing.PrivateKey().rawRepresentation)
        let B=BigUInt(b)
        guard B>0,B<n else {throw Failure("无效 SRP 参数")}
        let A=g.power(a,modulus:n)
        func pad(_ value:BigUInt)->Data {
            let d=value.serialize()
            return Data(repeating:0,count:384-d.count)+d
        }
        let u=BigUInt(hash(pad(A)+pad(B)))
        guard u>0 else {throw Failure("SRP 参数异常")}
        let k=BigUInt(hash(pad(n)+pad(g)))
        let x=BigUInt(hash(salt+hash(Data("Pair-Setup:"+pinValue))))
        let base=(B+n-(k*g.power(x,modulus:n))%n)%n
        let shared=hash(base.power(a+u*x,modulus:n).serialize())
        let prefix=Data(zip(hash(n.serialize()),hash(g.serialize())).map { $0 ^ $1 })
        var material=prefix+hash(Data("Pair-Setup"))+salt
        material.append(A.serialize());material.append(B.serialize());material.append(shared)
        let proof=hash(material)
        let confirm=try exchange(3,[(3,A.serialize()),(4,proof)])
        guard try confirm.get(4)==hash(A.serialize()+proof+shared) else {throw Failure("接收端校验失败")}
        guard pin != nil else { return (shared,nil) }
        let identity=Curve25519.Signing.PrivateKey(), client=Data(uuid())
        let publicKey=identity.publicKey.rawRepresentation
        func signBytes(_ role:String) ->Data {
            let tag="Pair-Setup-"+role+"-Sign-"
            return shared.derive(tag+"Salt",tag+"Info").withUnsafeBytes { Data($0) }
        }
        let signer=signBytes("Controller")+client+publicKey
        let name=Data("SuiSheng TV")
        let label=Data([0xE1,0x44])+Data("name")+byte(0x40+UInt8(name.count))+name
        let data=try tlv([(1,client),(3,publicKey),(10,identity.signature(for:signer)),(17,label)])
        let key=shared.derive("Pair-Setup-Encrypt-Salt","Pair-Setup-Encrypt-Info")
        let last=try exchange(5,[(5,seal(data,key,"PS-Msg05"))])
        let response=try Fields(openBox(last.get(5),key,"PS-Msg06"))
        let rid=try response.get(1), pub=try response.get(3)
        let receiver=try Curve25519.Signing.PublicKey(rawRepresentation:pub)
        guard receiver.isValidSignature(try response.get(10),for:signBytes("Accessory")+rid+pub) else {throw Failure("设备签名校验失败")}
        return (shared,PairRecord(id:client,seed:identity.rawRepresentation,receiverID:rid,receiverKey:pub))
    }
    func verify(_ record:PairRecord) throws ->Data {
        let ephemeral=Curve25519.KeyAgreement.PrivateKey()
        let ours=ephemeral.publicKey.rawRepresentation
        let response=try Fields(request("POST","/pair-verify",body:tlv([(6,byte(1)),(3,ours)]),hkp:3))
        let theirs=try response.get(3)
        let peer=try Curve25519.KeyAgreement.PublicKey(rawRepresentation:theirs)
        let shared=try ephemeral.sharedSecretFromKeyAgreement(with:peer).withUnsafeBytes{Data($0)}
        let key=shared.derive("Pair-Verify-Encrypt-Salt","Pair-Verify-Encrypt-Info")
        let proof=try Fields(openBox(response.get(5),key,"PV-Msg02"))
        let receiver=try Curve25519.Signing.PublicKey(rawRepresentation:record.receiverKey)
        guard try proof.get(1)==record.receiverID,
              receiver.isValidSignature(try proof.get(10),for:theirs+record.receiverID+ours) else {throw Failure("电视身份不匹配")}
        let sig=try Curve25519.Signing.PrivateKey(rawRepresentation:record.seed).signature(for:ours+record.id+theirs)
        let sealed=try seal(tlv([(1,record.id),(10,sig)]),key,"PV-Msg03")
        let done=try Fields(request("POST","/pair-verify",body:tlv([(6,byte(3)),(5,sealed)]),hkp:3))
        guard try done.get(6)==byte(4) else {throw Failure("电视验证失败")}
        return shared
    }
}
