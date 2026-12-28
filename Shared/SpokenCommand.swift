import Foundation

/// Normalize only the command envelope. A dictation, search or note body is opaque.
enum SpokenCommand {
  static let hindiHints = [
    "kholo", "karo", "dikhao", "neeche", "upar", "ruk jao",
    "naya tab", "pe click karo", "Safari kholo", "band karo", "likho", "phir",
  ]

  // Indian English can hear “pe” as the English word “pay” and “kholo”
  // as “colo”. Keep these near matches editable, never auto-click on a guess.
  static func needsReview(_ text: String) -> Bool {
    text.range(of: #"(?i)\b(?:colo|pay,? +(?:click|tap))\b"#, options: .regularExpression) != nil
  }

  static func control(_ text: String) -> String {
    let key = VoiceTurn.key(text)
    switch key {
    case "stop", "cancel", "stop vela", "ruk", "ruko", "ruk jao", "ruk ja", "रुक", "रुको", "रुक जाओ",
      "बस करो", "bas karo", "कैंसल", "स्टॉप", "cancel karo":
      return "stop"
    case "stop listening", "mute", "mute microphone", "mute the microphone", "mic band karo",
      "sunna band karo", "सुनना बंद करो", "माइक बंद करो", "माइक म्यूट करो":
      return "mute"
    case "clear", "clear pointer", "clear the pointer", "clear note", "clear the note",
      "hata do", "हटा दो", "नोट हटाओ", "pointer hatao", "clear karo":
      return "clear"
    default: return ""
    }
  }

  static func target(_ name: String) -> String {
    switch name.lowercased() {
    case "सफारी", "सफ़ारी": return "Safari"
    case "गूगल क्रोम", "क्रोम": return "Google Chrome"
    case "फाइंडर", "फ़ाइंडर": return "Finder"
    case "कैलकुलेटर", "कैलक्युलेटर": return "Calculator"
    case "नोट्स": return "Notes"
    case "टेक्स्ट एडिट", "टेक्स्टएडिट": return "TextEdit"
    case "मेल": return "Mail"
    case "मैप्स", "नक्शे": return "Maps"
    case "शॉर्टकट्स": return "Shortcuts"
    case "फाइल", "फ़ाइल", "फाइल मेनू", "फ़ाइल मेनू": return "File"
    case "एडिट": return "Edit"
    case "डाउनलोड्स": return "Downloads"
    case "इसे", "इसको", "उसको", "उसे", "is", "us", "isse", "ise", "isko", "usko": return "it"
    default: return name
    }
  }

  static func prefix(_ raw: String) -> String {
    let text = raw.replacingOccurrences(
      of:
        #"(?i)^(?:(?:hey,? +)?vela,? +|(?:can|could|would) you +|please,? +|go ahead and +|now,? +|on (?:my|this) mac,? +|वेला,? +|प्लीज़,? +|कृपया +|zara +|ज़रा +|ab +|अब +)+"#,
      with: "", options: .regularExpression)
    for (pattern, command) in [
      (#"^(?:type karo|टाइप करो|लिखो|likho|लिख दो|likh do)[:,]? +"#, "type "),
      (#"^(?:नोट करो|नोट लिखो|note karo|note likho)[:,]? +"#, "note "),
      (#"^(?:सर्च करो|खोजो|search karo|dhundo)[:,]? +"#, "search for "),
    ] {
      if let range = text.range(of: pattern, options: [.caseInsensitive, .regularExpression]) {
        return command + text[range.upperBound...]
      }
    }
    return text
  }

  static func step(_ raw: String) -> String {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: #"[.?!।]+$"#, with: "", options: .regularExpression)
    if text.range(
      of:
        #"(?i)^(?:open|click|show me|search for|directions to|define|search maps for|search youtube for) +"#,
      options: .regularExpression) != nil
    {
      return raw
    }
    let input = text.replacingOccurrences(of: #", +"#, with: " ", options: .regularExpression)
    let key = input.lowercased()
    switch key {
    case "naya tab kholo", "naya tab", "new tab kholo", "नया टैब खोलो", "नया टैब", "न्यू टैब खोलो",
      "न्यू टैब ओपन करो":
      return "new tab"
    case "nayi window kholo", "नई विंडो खोलो", "new window kholo": return "new window"
    case "window center karo", "विंडो सेंटर करो": return "center window"
    case "window maximize karo", "विंडो मैक्सिमाइज़ करो": return "maximize window"
    case "window minimize karo", "विंडो मिनिमाइज़ करो": return "minimize window"
    case "peeche jao", "piche jao", "पीछे जाओ", "wapas jao", "वापस जाओ", "back jao": return "go back"
    case "aage jao", "आगे जाओ": return "go forward"
    case "zoom in karo", "ज़ूम इन करो": return "zoom in"
    case "zoom out karo", "ज़ूम आउट करो": return "zoom out"
    case "इसे क्लिक करो", "इस पर क्लिक करो", "isko click karo", "ispe click karo", "uspe click karo":
      return "click it"
    case "flashlight on karo", "टॉर्च चालू करो", "torch chalu karo": return "flashlight on"
    case "flashlight off karo", "टॉर्च बंद करो", "torch band karo": return "flashlight off"
    case "battery kitni hai", "बैटरी कितनी है": return "battery level"
    default: break
    }
    for (pattern, direction) in [
      (#"neeche|niche|नीचे|down|डाउन"#, "down"), (#"upar|ऊपर|up|अप"#, "up"),
      (#"left|बाएँ|बाएं|baaye"#, "left"), (#"right|दाएँ|दाएं|daaye"#, "right"),
    ] {
      if key.range(
        of:
          "^(?:(?:scroll|स्क्रॉल|स्क्रोल) (?:\(pattern))|(?:\(pattern)) (?:scroll|स्क्रॉल|स्क्रोल)) (?:karo|kar do|करो|कर दो)$",
        options: .regularExpression) != nil
      {
        return "scroll " + direction
      }
    }
    for (pattern, command) in [
      (#" +(?:(?:ko|को) +)?(?:kholo|khol do|खोलो|खोल दो|खोलें|open karo|ओपन करो)$"#, "open "),
      (#" +(?:(?:pe|par|पर|पे|ko|को) +)?(?:double click|डबल क्लिक) (?:karo|करो|कर दो)$"#, "double click "),
      (#" +(?:(?:pe|par|पर|पे|ko|को) +)?(?:click|tap|क्लिक|टैप) (?:karo|kar do|करो|कर दो)$"#, "click "),
      (
        #" +(?:(?:ko|को) +)?(?:dikhao|dikha do|दिखाओ|दिखा दो|कहाँ है|कहां है|kahan hai|kidhar hai)$"#,
        "show me "
      ),
      (#" +(?:दबाओ|dabao|press karo)$"#, "press "),
    ] {
      if let range = input.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
        let arg = String(input[..<range.lowerBound])
        guard !arg.isEmpty else { return raw }
        return command + target(arg)
      }
    }
    return raw
  }
}
