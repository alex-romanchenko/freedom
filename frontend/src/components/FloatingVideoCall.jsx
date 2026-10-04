import { useEffect, useRef, useState } from 'react';
export default function FloatingVideoCall({ call, onOpen }) {
  const root = useRef(null);
  const drag = useRef(null);
  const [position, setPosition] = useState({ x: 20, y: 90 });
  useEffect(() => { call.attachVideoStreams(); }, [call.attachVideoStreams]);
  const clamp = (x, y) => {
    const bounds = root.current?.getBoundingClientRect();
    return { x: Math.max(0, Math.min(x, window.innerWidth - (bounds?.width || 320))), y: Math.max(0, Math.min(y, window.innerHeight - (bounds?.height || 230))) };
  };
  useEffect(() => {
    const resize = () => setPosition((value) => clamp(value.x, value.y));
    window.addEventListener('resize', resize); return () => window.removeEventListener('resize', resize);
  }, []);
  return <aside ref={root} className="floating-video-call" style={{ left: position.x, top: position.y }}>
    <header onPointerDown={(event) => { drag.current = { x: event.clientX - position.x, y: event.clientY - position.y }; event.currentTarget.setPointerCapture(event.pointerId); }} onPointerMove={(event) => { if (drag.current) setPosition(clamp(event.clientX - drag.current.x, event.clientY - drag.current.y)); }} onPointerUp={() => { drag.current = null; }} onPointerCancel={() => { drag.current = null; }}>Freedom · {call.callStatus}</header>
    <video className="floating-remote" ref={call.remoteVideoRef} autoPlay playsInline />
    <video className="floating-local" ref={call.localVideoRef} autoPlay playsInline muted />
    <footer><button onClick={onOpen}>↗</button><button onClick={call.toggleMute}>{call.isMuted ? '🔇' : '🎙'}</button><button onClick={call.endCall}>☎ ✕</button></footer>
  </aside>;
}
