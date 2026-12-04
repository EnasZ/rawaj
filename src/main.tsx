import {createRoot} from 'react-dom/client';
import App from './App.tsx';
import {FirestoreErrorBoundary} from './firebaseBranchSync';
import './index.css';

createRoot(document.getElementById('root')!).render(
  <FirestoreErrorBoundary>
    <App />
  </FirestoreErrorBoundary>,
);
