import AppKit
import Foundation

@main
struct StatusIconCheck {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let rows: [(Bool,Bool,Double,SupplyState)] = [
            (true,true,1.2,.charging), (true,false,0,.holding),
            (true,false,-1.2,.wiredDrain), (false,false,-1.2,.battery)
        ]
        var images = Set<Data>()
        var templates = Set<Data>()
        let canvas = NSImage(size:NSSize(width:360,height:86))
        canvas.lockFocus()
        NSColor.white.setFill()
        NSBezierPath(rect:NSRect(x:0,y:0,width:360,height:86)).fill()
        for (i,row) in rows.enumerated() {
            let battery: [String:Any] = ["Charging":row.1,"FullyCharged":false,"Voltage":12,
                "Amperage":row.2,"CycleCount":140,"DesignCapacity":6000,"MaxCapacity":5500,"InputVoltage":20,"InputAmperage":0.5]
            let payload: [String:Any] = ["battery":battery,"plugged":row.0,"percent":65,"configError":false]
            let reading = try JSONDecoder().decode(Reading.self,from:JSONSerialization.data(withJSONObject:payload))
            precondition(reading.supply == row.3)
            let x = CGFloat(i) * 90 + 24
            for colored in [true,false] {
                let icon = StatusIcon.draw(level:65,state:reading.supply,style:MenuStyle.live.rawValue,
                                           showPercent:true,colored:colored)
                precondition(icon.isTemplate == !colored)
                precondition(icon.size == NSSize(width:35,height:18))
                if colored { images.insert(icon.tiffRepresentation!) } else { templates.insert(icon.tiffRepresentation!) }
                icon.draw(at:NSPoint(x:x,y:colored ? 56 : 34),from:.zero,operation:.sourceOver,fraction:1)
            }
            (row.3.rawValue as NSString).draw(at:NSPoint(x:x-7,y:9),withAttributes:[
                .font:NSFont.systemFont(ofSize:12),.foregroundColor:NSColor.black])
        }
        canvas.unlockFocus()
        precondition(images.count == rows.count && templates.count == rows.count)
        for colored in [true,false] {
            for level in [nil,0,1,9,65,99,100] as [Int?] {
                for state in SupplyState.allCases {
                    let icon = StatusIcon.draw(level:level,state:state,style:MenuStyle.live.rawValue,
                                               showPercent:true,colored:colored)
                    precondition(icon.size.width == 35 && icon.tiffRepresentation != nil)
                }
            }
            let small = StatusIcon.draw(level:10,state:.battery,style:MenuStyle.live.rawValue,showPercent:false,colored:colored)
            let full = StatusIcon.draw(level:100,state:.battery,style:MenuStyle.live.rawValue,showPercent:false,colored:colored)
            precondition(small.tiffRepresentation != full.tiffRepresentation && small.size.width == 25)
            let withPower = StatusIcon.draw(level:65,state:.battery,style:MenuStyle.live.rawValue,
                                            showPercent:true,colored:colored,power:"-6.1 W")
            precondition(withPower.size.width > 35)
        }
        if let path = CommandLine.arguments.dropFirst().first {
            let data = NSBitmapImageRep(data:canvas.tiffRepresentation!)!.representation(using:.png,properties:[:])!
            try data.write(to:URL(fileURLWithPath:path))
        }
        print("Verified four supply states, unique status glyphs, template rendering and fill levels.")
    }
}
