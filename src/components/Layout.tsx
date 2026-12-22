import type { ReactNode } from 'react'
import { Outlet } from 'react-router-dom'
import Header from './Header'
import Footer from './Footer'

export default function Layout({ children, onLogout }: { children?: ReactNode; onLogout?: () => void }) {
  return <div className="site-shell"><Header onLogout={onLogout} /><main>{children ?? <Outlet />}</main><Footer /></div>
}
