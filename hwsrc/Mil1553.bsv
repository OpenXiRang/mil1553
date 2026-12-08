package Mil1553;

import Vector::*;
import ConfigReg::*;
import RegIf::*;
import Mil1553Regs::*;

typedef struct {
  Bool dualBus;
} Mil1553Cfg;

interface Mil1553Ifc#(numeric type aw, numeric type dw, numeric type subaddrs);
  interface RegIf#(aw, dw) regs;
  (* always_ready *) method Bool irq;
endinterface

module mkMil1553#(Mil1553Cfg cfg)(Mil1553Ifc#(aw, dw, subaddrs))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_w0, 32, dw));

  Mil1553RegsIfc#(aw, dw) r <- mkMil1553Regs;

  Integer nSa = valueOf(subaddrs);
  Vector#(subaddrs, Reg#(Bit#(16))) rtBank <- replicateM(mkConfigReg(0));
  Reg#(Bit#(20)) frmR    <- mkConfigReg(0);
  Reg#(Bit#(16)) rxR     <- mkConfigReg(0);
  Reg#(Bool)     parOkR  <- mkConfigReg(False);
  Reg#(Bool)     doneR   <- mkConfigReg(False);
  Reg#(Bit#(8))  cntR    <- mkConfigReg(0);

  Reg#(Bool)     goP[2]  <- mkCReg(2, False);

  (* no_implicit_conditions, fire_when_enabled *)
  rule drive_regs;
    Bit#(16) n16 = fromInteger(nSa);
    r.arch_id_in(32'h0600_0077);
    r.cap_in({ 15'b0, pack(cfg.dualBus), n16 });
    r.version_in(32'h0001_0000);
    r.tx_frame20_in(zeroExtend(frmR));
    r.rx_wdata_in(zeroExtend(rxR));
    r.sts_in({ 16'b0, cntR, 5'b0, pack(cfg.dualBus && r.ctrl[1] == 1'b1), pack(parOkR), pack(doneR) });
  endrule

  rule step_1553;
    if (goP[0]) begin
      goP[0] <= False;
      Bit#(16) cmd = r.cmd_word[15:0];
      Bit#(1) tr   = cmd[10]; // 0=BC->RT receive, 1=RT->BC transmit
      Bit#(5) sa   = cmd[9:5];
      if (tr == 1'b0) begin
        Bit#(16) d = r.tx_wdata[15:0];
        Bit#(1) oddP = ~(^(d));
        Bit#(20) f = { 3'b001, d, oddP };
        frmR <= f;
        for (Integer i = 0; i < nSa; i = i + 1)
          if (sa == fromInteger(i)) rtBank[i] <= d;
        rxR    <= d;
        parOkR <= (^(f[16:0]) == 1'b1);
      end else begin
        Bit#(16) rv = 0;
        for (Integer i = 0; i < nSa; i = i + 1)
          if (sa == fromInteger(i)) rv = rtBank[i];
        Bit#(1) oddP = ~(^(rv));
        frmR   <= { 3'b110, rv, oddP };
        rxR    <= rv;
        parOkR <= True;
      end
      cntR  <= cntR + 1;
      doneR <= True;
    end
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      Bit#(8) a = truncate(req.addr);
      if (req.write && a == 8'h0C && r.ctrl[0] == 1'b1) begin
        Bit#(32) v = truncate(req.wdata);
        if (v[0] == 1'b1) goP[1] <= True;
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface

  method Bool irq = doneR && (r.ctrl[2] == 1'b1);
endmodule

endpackage
