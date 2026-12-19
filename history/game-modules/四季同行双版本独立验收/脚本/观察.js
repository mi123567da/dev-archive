// Test instrumentation only. No message content, addresses, profile keys or identifiers exported.
(() => {
  const nativeRAF=requestAnimationFrame.bind(window);
  const Native=WebSocket;
  const meter=window.s30={frames:[],lag:0,block:false,held:0,late:[],acks:0,sent:0,state:0,full:0,welcomes:0,
    begin(){this.frames=[];this.record=true;},
    end(){this.record=false;return this.frames;},
    drop(){this.socket.close(1000);}};
  window.requestAnimationFrame=function(cb) {
    if(cb.name!=='frame')return nativeRAF(cb);
    return nativeRAF(function(time) {
      const start=performance.now();
      try{return cb.call(window,time);}
      finally{if(meter.record)meter.frames.push([time,performance.now()-start]);}
    });
  };
  class TestWS extends Native {
    constructor(url,...args) {
      if(url!=='ws://'+location.host+'/ws'||location.hostname!=='127.0.0.1')throw new Error('loopback restriction');
      super(url,...args);
      meter.socket=this;
      this.addEventListener('message',event=>{
        if(typeof event.data!=='string')return;
        if(event.data.startsWith('{"type":"stateFrame"')){
          meter.state++;
          if(event.data.includes('"base":null'))meter.full++;
        }
        if(event.data.startsWith('{"type":"welcome"'))meter.welcomes++;
      });
    }
    send(data){
      const ack=typeof data==='string' && data.startsWith('{"type":"stateAck"');
      if(ack && meter.block){meter.held++;return;}
      if(ack)meter.acks++;
      if(!meter.lag)return super.send(data);
      const t=performance.now();
      const delay=meter.lag;
      setTimeout(()=>{
        if(this.readyState===Native.OPEN){
          super.send(data);
          meter.sent++;meter.late.push(performance.now()-t);
        }
      },delay);
    }
  }
  window.WebSocket=TestWS;
})();
