import Foundation

// dormant-credential cti <hostitel/login>
// Vypíše token účtu z Klíčenky. Volá ho jen příkaz `dormant`, i z launchd, když aplikace neběží.
// Identifikátor podpisu (eu.nexusstack.dormant.credential) se nesmí mezi verzemi změnit:
// váže se na něj přístup k tokenům uloženým dřív.

let argumenty = CommandLine.arguments
guard argumenty.count == 3, argumenty[1] == "cti" else {
    FileHandle.standardError.write(Data("Použití: dormant-credential cti <hostitel/login>\n".utf8))
    exit(64)
}
do {
    print(try Klicenka().precti(ucet: argumenty[2]))
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
