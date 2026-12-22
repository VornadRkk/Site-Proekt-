import { useEffect, useRef, useState } from 'react'
import { NavLink, useLocation } from 'react-router-dom'
import { authAllowed } from '../api/auth'

const navItems = [{ to: '/', label: 'Главная', end: true }, { to: '/services', label: 'Услуги' }, { to: '/portfolio', label: 'Портфолио' }, { to: '/pricing', label: 'Стоимость' }, { to: '/contacts', label: 'Контакты' }]

export default function Header({ onLogout }: { onLogout?: () => void }) {
  const [isMenuOpen, setIsMenuOpen] = useState(false)
  const headerRef = useRef<HTMLElement>(null)
  const menuButtonRef = useRef<HTMLButtonElement>(null)
  const location = useLocation()

  useEffect(() => { setIsMenuOpen(false) }, [location.pathname, location.search])

  useEffect(() => {
    if (!isMenuOpen) return
    const closeOnEscape = (event: KeyboardEvent) => {
      if (event.key === 'Escape') { setIsMenuOpen(false); menuButtonRef.current?.focus() }
    }
    const closeOutside = (event: PointerEvent) => {
      if (event.target instanceof Node && !headerRef.current?.contains(event.target)) setIsMenuOpen(false)
    }
    document.addEventListener('keydown', closeOnEscape)
    document.addEventListener('pointerdown', closeOutside)
    return () => {
      document.removeEventListener('keydown', closeOnEscape)
      document.removeEventListener('pointerdown', closeOutside)
    }
  }, [isMenuOpen])

  return <header className="site-header sticky-top" ref={headerRef}><nav className="navbar navbar-expand-lg" aria-label="Главная навигация"><div className="container">
    <NavLink className="navbar-brand brand-mark" to="/" aria-label="Date and Time — главная" onClick={() => setIsMenuOpen(false)}><span>DATE</span><i aria-hidden="true" /><span>TIME</span></NavLink>
    {onLogout && <button className="btn btn-outline-dark rounded-pill ms-auto ms-lg-2 me-2 me-lg-0 order-lg-last" type="button" onClick={onLogout}>Выйти</button>}
    <button className="navbar-toggler" ref={menuButtonRef} type="button" aria-controls="mainNavigation" aria-expanded={isMenuOpen} aria-label={isMenuOpen ? 'Закрыть меню' : 'Открыть меню'} onClick={() => setIsMenuOpen((current) => !current)}><span className="navbar-toggler-icon" /></button>
    <div className={`collapse navbar-collapse${isMenuOpen ? ' show' : ''}`} id="mainNavigation"><ul className="navbar-nav ms-auto align-items-lg-center gap-lg-2">
      {navItems.map((item) => <li className="nav-item" key={item.to}><NavLink className={({ isActive }) => `nav-link${isActive ? ' active' : ''}`} to={item.to} end={item.end} onClick={() => setIsMenuOpen(false)}>{item.label}</NavLink></li>)}
      {authAllowed && <li className="nav-item"><NavLink className="nav-link" to="/account" onClick={() => setIsMenuOpen(false)}>Личный кабинет</NavLink></li>}<li className="nav-item ms-lg-3"><NavLink className="btn btn-dark rounded-pill px-4" to="/request" onClick={() => setIsMenuOpen(false)}>Обсудить проект</NavLink></li>
    </ul></div>
  </div></nav></header>
}
