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
        let canvas = NSImage(size:NSSize(width:510,height:70))
        canvas.lockFocus()
        NSColor.white.setFill()
        NSBezierPath(rect:NSRect(x:0,y:0,width:510,height:70)).fill()
        for (i,row) in rows.enumerated() {
            let battery: [String:Any] = ["Charging":row.1,"FullyCharged":false,"Voltage":12,
                "Amperage":row.2,"CycleCount":140,"DesignCapacity":6000,"MaxCapacity":5500,"InputVoltage":20,"InputAmperage":0.5]
            let payload: [String:Any] = ["battery":battery,"plugged":row.0,"percent":65,"configError":false]
            let reading = try JSONDecoder().decode(Reading.self,from:JSONSerialization.data(withJSONObject:payload))
            precondition(reading.supply == row.3)
            let icon = StatusIcon.draw(level:65,state:reading.supply,style:MenuStyle.live.rawValue,suffix:"65%")
            precondition(icon.isTemplate)
            images.insert(icon.tiffRepresentation!)
            icon.draw(in:NSRect(x:CGFloat(i)*126+16,y:34,width:icon.size.width,height:icon.size.height))
            (row.3.rawValue as NSString).draw(at:NSPoint(x:CGFloat(i)*126+16,y:10),withAttributes:[
                .font:NSFont.systemFont(ofSize:12),.foregroundColor:NSColor.black])
        }
        canvas.unlockFocus()
        precondition(images.count == rows.count)
        let low = StatusIcon.draw(level:10,state:.battery,style:MenuStyle.level.rawValue,suffix:"")
        let high = StatusIcon.draw(level:90,state:.battery,style:MenuStyle.level.rawValue,suffix:"")
        precondition(low.tiffRepresentation != high.tiffRepresentation)
        if let path = CommandLine.arguments.dropFirst().first {
            let data = NSBitmapImageRep(data:canvas.tiffRepresentation!)!.representation(using:.png,properties:[:])!
            try data.write(to:URL(fileURLWithPath:path))
        }
        print("Verified four supply states, unique status glyphs, template rendering and fill levels.")
    }
}
