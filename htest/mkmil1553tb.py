"""MIL-STD-1553B behavioral testbench: BC->RT write, 20-bit odd parity framing, RT->BC readback."""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
out.mkdir(parents=True, exist_ok=True)
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
k = cfg.get("knobs") or {}
sa = int(k.get("subaddrs", 8))
db = bool(k.get("dualBus", True))

(out / f"Mil1553{label}Tb.bsv").write_text(f'''package Mil1553{label}Tb;

import ConfigReg::*;
import RegIf::*;
import Mil1553::*;

(* synthesize *)
module mkMil1553{label}Tb(Empty);
  Mil1553Ifc#(8, 32, {sa}) dut <- mkMil1553(Mil1553Cfg {{ dualBus: {str(db).title()} }});
  Reg#(Bit#(8)) step <- mkConfigReg(0);
  Reg#(Bool) bad <- mkReg(False);
  Reg#(Bool) irqObs <- mkConfigReg(False);

  rule obs_irq;
    irqObs <= dut.irq;
  endrule

  rule run;
    Bool failNow = False;
    case (step)
      0: noAction;
      1: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h00, write: True, wdata: 32'h7, wstrb: 4'hF }});
      end
      2: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'h0841, wstrb: 4'hF }}); // RT=1, TR=0, SA=2
      end
      3: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h08, write: True, wdata: 32'hCAFE, wstrb: 4'hF }});
      end
      4: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h0C, write: True, wdata: 32'h1, wstrb: 4'hF }});
      end
      7: begin
        let f20 <- dut.regs.access(RegReq {{ addr: 8'h10, write: False, wdata: 0, wstrb: 4'hF }});
        let st  <- dut.regs.access(RegReq {{ addr: 8'h18, write: False, wdata: 0, wstrb: 4'hF }});
        if (!irqObs || f20.rdata[16:1] != 16'hCAFE || st.rdata[1:0] != 2'b11) begin
          $display("FAIL 1553 wr f=%05x st=%08h irq=%b", f20.rdata, st.rdata, irqObs);
          failNow = True;
        end
      end
      8: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h04, write: True, wdata: 32'h0C41, wstrb: 4'hF }}); // TR=1, SA=2
      end
      9: begin
        let _ <- dut.regs.access(RegReq {{ addr: 8'h0C, write: True, wdata: 32'h1, wstrb: 4'hF }});
      end
      11: begin
        let rx <- dut.regs.access(RegReq {{ addr: 8'h14, write: False, wdata: 0, wstrb: 4'hF }});
        if (rx.rdata != 32'hCAFE) begin $display("FAIL 1553 rd=%04x", rx.rdata); failNow = True; end
      end
      default: if (step >= 13) begin
        if (bad || failNow) $finish(1);
        else begin $display("PASS Mil1553Tb"); $finish(0); end
      end
    endcase
    if (failNow) bad <= True;
    step <= step + 1;
  endrule
endmodule

endpackage
''', encoding="utf-8")
